# nix-unit tests for on-event when helpers.
{ lib, ... }:
let
  inherit (import ../flake-module/types/on-event.nix { inherit lib; }) whenFromOption;
in
{
  perSystem.nix-unit.tests.on-event = {
    testWhenFromTrue = {
      expr = whenFromOption "pull_request" true;
      expected = { };
    };

    testWhenFromNull = {
      expr = whenFromOption "pull_request" null;
      expected = null;
    };

    testWhenFromFalseThrows = {
      expr = (builtins.tryEval (whenFromOption "comment" false)).success;
      expected = false;
    };

    testWhenOmitsNulls = {
      expr = whenFromOption "pull_request" {
        permission = "write";
        labels = [ "preview" ];
        branches = null;
        status = null;
        modified = null;
      };
      expected = {
        permission = "write";
        labels = [ "preview" ];
      };
    };
  };
}
