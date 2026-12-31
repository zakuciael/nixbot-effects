{ lib, ... }:
let
  inherit (lib) mkOptionDefault;
in
{
  nixbot-effects = { inputs', ... }: {
    _module.args.pkgs = mkOptionDefault (
      builtins.seq (inputs'.nixpkgs
        or (throw "flake-parts: The flake does not have a `nixpkgs` input. Please add it, or set `nixbot-effects._module.args.pkgs` yourself.")
      ) inputs'.nixpkgs.legacyPackages
    );
  };
}
