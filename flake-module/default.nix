# The flake export supplies our inputs. Direct imports use the consumer's inputs.
{ inputs, ... }:
let
  source =
    inputs.nixbot
      or (throw "nixbot-effects: Direct imports require a nixbot input. Add inputs.nixbot or use nixbot-effects.flakeModule.");
  nixbot.lib = source.lib or (import "${source}/nix/lib.nix");
in
{
  imports = [
    ./options.nix
    ./system.nix
    ./nixpkgs.nix
    ./herculesCI.nix
  ];

  hci-effects = { pkgs, ... }: {
    _module.args.hci-effects = import ../effects { inherit pkgs nixbot; };
  };
}
