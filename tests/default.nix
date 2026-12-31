{ inputs, ... }:
{
  imports = [
    inputs.nix-unit.modules.flake.default
    ./cache-pin.nix
    ./fnmatch.nix
    ./hercules-ci.nix
    ./on-event.nix
    ./on-push.nix
  ];

  perSystem.nix-unit.inputs = {
    inherit (inputs)
      nixpkgs
      nixbot
      flake-parts
      nix-unit
      ;
  };
}
