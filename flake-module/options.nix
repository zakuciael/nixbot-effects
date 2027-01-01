{
  self,
  config,
  lib,
  flake-parts-lib,
  getSystem,
  ...
}:
let
  inherit (lib)
    mkOption
    types
    mapAttrs
    ;
  inherit (lib.strings) escapeNixIdentifier;
  inherit (flake-parts-lib) mkPerSystemType;

  rootConfig = config;

  onPush = import ./types/on-push.nix { inherit lib; };
  onSchedule = import ./types/on-schedule.nix { inherit lib; };
  onEvent = import ./types/on-event.nix { inherit lib; };

  # NixBot selects effects by unquoted attribute path. Its push and event
  # walkers treat these keys as metadata on the parent instead of child names.
  validEffectName =
    name:
    escapeNixIdentifier name == name
    && !builtins.elem name [
      "_type"
      "dependencies"
      "effectScript"
      "isEffect"
      "recurseForDerivations"
      "run"
    ];
in
{
  options = {
    nixbot-effects = mkOption {
      type = mkPerSystemType (
        { system, ... }:
        {
          _file = ./flake-module.nix;
          options = {
            repo = (import ./types/repo.nix { inherit lib; }).option;

            jobs = mkOption {
              description = "Each job pairs one effect with exactly one non-null trigger under `on`.";
              type = types.lazyAttrsOf (
                types.submodule (
                  { name, ... }: {
                    options = {
                      namespace = mkOption {
                        type = types.nullOr types.str;
                        default = null;
                        description = ''
                          Group this job under `<namespace>.<name>` in NixBot.
                          A namespace must differ from every job name.
                          Without a namespace, pushes use `<name>.default` and events
                          use `<name>`. Cannot be combined with `on.schedule`.
                        '';
                      };
                      effect = mkOption {
                        type = types.package;
                        apply = effect: if effect ? __withJobName then effect.__withJobName name else effect;
                        description = ''
                          The effect derivation for this job. `effects.mkEffect` uses
                          the job name unless you supply an explicit `name`.
                        '';
                      };
                      on = {
                        push = onPush.option;
                        schedule = onSchedule.option;
                      }
                      // onEvent.onOptions;
                    };
                  }
                )
              );
            };
          };

          config = {
            _module.args = {
              inputs' = mapAttrs (
                inputName: input:
                builtins.addErrorContext
                  "while retrieving system-dependent attributes for input ${escapeNixIdentifier inputName}"
                  (
                    if input._type or null == "flake" then
                      rootConfig.perInput system input
                    else
                      throw "Trying to retrieve system-dependent attributes for input ${escapeNixIdentifier inputName}, but this input is not a flake. Perhaps flake = false was added to the input declarations by mistake, or you meant to use a different input, or you meant to use plain old inputs, not inputs'."
                  )
              ) self.inputs;

              self' = builtins.addErrorContext "while retrieving system-dependent attributes for a flake's own outputs" (
                rootConfig.perInput system self
              );

              config' = builtins.addErrorContext "while retrieving system-dependent config" (getSystem system);
            };
          };
        }
      );

      apply =
        modules: primaryRepo:
        let
          evaluated = lib.evalModules {
            modules = [
              {
                _file = "herculesCI parameters";
                config = {
                  # Filter out values which are unavailable and therefore null.
                  repo = {
                    inherit (primaryRepo) ref rev shortRev;
                    branch = primaryRepo.branch or null;
                    tag = primaryRepo.tag or null;
                  }
                  // lib.filterAttrs (k: v: v != null) {
                    remoteHttpUrl = primaryRepo.remoteHttpUrl or null;
                    remoteSshUrl = primaryRepo.remoteSshUrl or null;
                    webUrl = primaryRepo.webUrl or null;
                    forgeType = primaryRepo.forgeType or null;
                    owner = primaryRepo.owner or null;
                    name = primaryRepo.name or null;
                  };
                };
              }
            ]
            ++ modules;
            prefix = [ "nixbot-effects" ];
            specialArgs = {
              system = config.defaultEffectSystem;
            };
            class = "nixbot-effects";
          };
          # mapAttrs' must evaluate each name. Check triggers and namespaces
          # before returning the job set, while keeping derivations lazy.
          jobs = lib.mapAttrs' (
            name: job:
            let
              # Count declarations before resolving push filters. A false push
              # still declares a dependency-only build.
              triggers = builtins.attrNames (lib.filterAttrs (_: value: value != null) job.on);
              declared =
                if triggers == [ ] then "none" else lib.concatMapStringsSep ", " (key: "on.${key}") triggers;
            in
            if builtins.length triggers != 1 then
              throw ''
                nixbot-effects.jobs.${name}: expected exactly one trigger, found ${declared}.
                Set one of `on.push`, `on.schedule` or `on.<event>` per job.
              ''
            else if job.namespace != null && job.on.schedule != null then
              throw "nixbot-effects.jobs.${name}: cannot combine `namespace` with `on.schedule`."
            else if job.namespace != null && builtins.hasAttr job.namespace evaluated.config.jobs then
              throw "nixbot-effects.jobs.${name}.namespace: `${job.namespace}` conflicts with jobs.${job.namespace}."
            else if job.namespace != null && escapeNixIdentifier job.namespace != job.namespace then
              throw "nixbot-effects.jobs.${name}.namespace: use an unquoted Nix identifier."
            else if job.namespace != null && !validEffectName name then
              throw "nixbot-effects.jobs.${name}: invalid or reserved NixBot effect name."
            else
              lib.nameValuePair name (
                job
                // {
                  on = job.on // {
                    push = onPush.resolvePush evaluated.config.repo job.on.push;
                  };
                }
              )
          ) evaluated.config.jobs;
        in
        jobs;
    };
  };
}
