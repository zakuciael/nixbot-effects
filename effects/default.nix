{ pkgs, nixbot }:
let
  upstream = nixbot.lib.effects { inherit pkgs; };
  customFunctions = pkgs.makeSetupHook {
    name = "nixbot-custom-helpers";
  } ./scripts/effects-custom-funcs.sh;

  # Upstream constructors close over their own mkEffect. Add our shell
  # functions to each result so they also work outside a job declaration.
  withHelpers =
    makeEffect: args:
    (makeEffect args).overrideAttrs (old: {
      nativeBuildInputs = old.nativeBuildInputs ++ [ customFunctions ];
    });

  # Only the job submodule knows the attribute name. Keep mkEffect usable
  # outside jobs and pass the name to NixBot only when the caller omitted it.
  mkEffect =
    args:
    withHelpers upstream.mkEffect args
    // pkgs.lib.optionalAttrs (!(args ? name)) {
      __withJobName = name: mkEffect (args // { name = pkgs.lib.strings.sanitizeDerivationName name; });
    };
in
{
  # The module handles runIf when it resolves on.push.
  inherit (upstream) ssh;
  inherit mkEffect;
  runNixOS = withHelpers upstream.runNixOS;
  runNixDarwin = withHelpers upstream.runNixDarwin;
  flakeUpdate = withHelpers upstream.flakeUpdate;
  mkCachePin = pkgs.callPackage ./mk-cache-pin.nix { inherit mkEffect; };
}
