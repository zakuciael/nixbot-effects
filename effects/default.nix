{ pkgs, ... }:
let
  inherit (pkgs) callPackage;
  mkEffect = callPackage ./mk-effect.nix { };
in
{
  inherit mkEffect;
  mkCachePin = callPackage ./mk-cache-pin.nix { inherit mkEffect; };
  # Runs a script on a host over ssh, like hercules-ci-effects' `ssh`.
  ssh = callPackage ./call-ssh.nix { };
}
