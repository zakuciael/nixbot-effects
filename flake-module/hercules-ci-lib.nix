# Pure helpers used to build `flake.herculesCI` from resolved jobs.
{ lib }:
let
  onEvent = import ./types/on-event.nix { inherit lib; };
  inherit (onEvent) eventKinds whenFromOption;

  /*
    Wrap an effect so Hercules CI either runs it (`condition == true`) or
    only builds its dependencies (`condition == false`).
  */
  runIf =
    condition: effect:
    if condition then
      { run = effect; }
    else
      {
        dependencies = effect.inputDerivation // {
          isEffect = false;
          buildDependenciesOnly = true;
        };
      };

  /*
    Normalize one `after` entry:
    - string `"job"` → `[ "job" "default" ]`
    - string `"namespace.job"` → `[ "namespace" "job" ]`
    - list (full attr path) left as-is
  */
  normalizeAfterEntry =
    entry:
    if builtins.isString entry then
      let
        path = lib.splitString "." entry;
      in
      if builtins.length path == 1 then path ++ [ "default" ] else path
    else if builtins.isList entry then
      entry
    else
      throw ''
        nixbot-effects: `after` entries must be a job name, a dotted effect name
        or an attribute path, e.g. `"deploy"`, `"deploy.web"` or [ "deploy" "web" ].
      '';

  # Resolve wildcards from push job names only. Reading the effects here
  # could recursively evaluate their own dependencies.
  normalizeAfter =
    pushGroups: jobName:
    builtins.concatMap (
      entry:
      if builtins.isString entry && lib.hasSuffix ".*" entry then
        let
          namespace = lib.removeSuffix ".*" entry;
          matches = builtins.filter (job: hasNamespace job && job.name != jobName) (
            pushGroups.${namespace} or [ ]
          );
        in
        if matches == [ ] then
          throw "nixbot-effects.jobs.${jobName}: `after` pattern `${entry}` matches no other push jobs."
        else
          map (job: [
            namespace
            job.name
          ]) matches
      else
        [ (normalizeAfterEntry entry) ]
    );

  effectAfter =
    effect:
    if effect ? passthru && effect.passthru ? after then effect.passthru.after else effect.after or [ ];

  effectWhen =
    effect:
    if effect ? passthru && effect.passthru ? when then effect.passthru.when else effect.when or { };

  /*
    Expand string dependencies to attribute paths in `passthru.after` and
    the top-level `after` read by NixBot.
  */
  withNormalizedAfter =
    pushGroups: jobName: effect:
    let
      raw = effectAfter effect;
      normalized = normalizeAfter pushGroups jobName raw;
      passthru = (effect.passthru or { }) // {
        after = normalized;
      };
    in
    if normalized == raw then
      effect
    else if effect ? overrideAttrs then
      effect.overrideAttrs (_old: {
        inherit passthru;
      })
    else
      effect
      // {
        after = normalized;
        inherit passthru;
      };

  /*
    Attach `when` for an onEvent effect. Rejects non-empty `mkEffect.when` or
    `after` — event jobs own conditions via `on.<event>`, and nixbot ignores
    `after` on event effects.
  */
  withEventWhen =
    jobName: kind: when: effect:
    let
      existingWhen = effectWhen effect;
      existingAfter = effectAfter effect;
    in
    if existingWhen != { } then
      throw ''
        nixbot-effects.jobs.${jobName}: effect has a non-empty `when`; for
        `on.${kind}` jobs set conditions on `on.${kind}` instead.
      ''
    else if existingAfter != [ ] then
      throw ''
        nixbot-effects.jobs.${jobName}: effect has a non-empty `after`, but
        nixbot does not support `after` on `onEvent` effects.
      ''
    else
      let
        passthru = (effect.passthru or { }) // {
          inherit when;
          after = [ ];
        };
      in
      if effect ? overrideAttrs then
        effect.overrideAttrs (_old: {
          inherit passthru;
        })
      else
        effect
        // {
          inherit when passthru;
        };

  hasNamespace = job: job.namespace or null != null;

  # Group each trigger separately. A false push still builds dependencies.
  groupJobs =
    trigger: jobs:
    let
      enabled = lib.filterAttrs (_: job: job.on.${trigger} or null != null) jobs;
      named = lib.mapAttrsToList (name: job: job // { inherit name; }) enabled;
    in
    lib.groupBy (job: if hasNamespace job then job.namespace else job.name) named;

  # Namespace validation guarantees a group contains either named jobs
  # or one job with its original default output.
  groupEffects =
    group: makeEffect:
    lib.genAttrs' group (job: {
      name = if hasNamespace job then job.name else "default";
      value = makeEffect job;
    });

  # Events without a namespace use the job name directly.
  mkOnEvent =
    jobs:
    let
      forKind =
        kind:
        let
          makeEffect = job: withEventWhen job.name kind (whenFromOption kind job.on.${kind}) job.effect;
          forGroup =
            _: group:
            let
              first = builtins.head group;
            in
            if hasNamespace first then groupEffects group makeEffect else makeEffect first;
        in
        lib.mapAttrs forGroup (groupJobs kind jobs);
    in
    lib.filterAttrs (_: groups: groups != { }) (lib.genAttrs eventKinds forKind);

  mkOutputs =
    jobs:
    let
      pushGroups = groupJobs "push" jobs;
      normalize = withNormalizedAfter pushGroups;
    in
    {
      onPush = lib.mapAttrs (_: group: {
        outputs.effects = groupEffects group (job: runIf job.on.push (normalize job.name job.effect));
      }) pushGroups;

      onSchedule = lib.mapAttrs (name: job: {
        when = job.on.schedule;
        outputs.effects.default = normalize name job.effect;
      }) (lib.filterAttrs (_: job: job.on.schedule != null) jobs);

      onEvent = mkOnEvent jobs;
    };
in
{
  inherit
    runIf
    mkOutputs
    mkOnEvent
    normalizeAfter
    normalizeAfterEntry
    withNormalizedAfter
    withEventWhen
    ;
}
