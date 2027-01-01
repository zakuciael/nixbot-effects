{
  config,
  lib,
  ...
}:
let
  inherit (import ./hercules-ci-lib.nix { inherit lib; }) mkOutputs;
in
{
  config = {
    flake.herculesCI =
      {
        primaryRepo ? throw "`<flake>.outputs.herculesCI` requires a `primaryRepo` argument.",
        ...
      }:
      let
        jobs = config.nixbot-effects primaryRepo;
      in
      # Validate all jobs before exposing any of the three trigger outputs.
      builtins.seq jobs (mkOutputs jobs);
  };
}
