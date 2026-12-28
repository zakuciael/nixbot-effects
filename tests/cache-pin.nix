{ lib, pkgs }:
let
  inherit (import ../effects { inherit pkgs; }) mkCachePin;
  serverUrl = "https://cache.example.com";
  effect = mkCachePin {
    inherit serverUrl;
    idTokenAudiences = [ "https://vault.example.com" ];
    pins = {
      openssl = pkgs.openssl;
      openssl-headers = pkgs.openssl.dev;
    };
  };
in
{
  # A script can contain the right path text but lose the dependency that
  # makes NixBot build that output before starting the sandbox.
  testSelectedOutputs = {
    expr =
      builtins.getContext effect.effectScript
      |> lib.intersectAttrs (builtins.getContext "${pkgs.openssl}");
    expected = builtins.getContext "${pkgs.openssl} ${pkgs.openssl.dev}";
  };

  testCacheAudienceWithCallerAudiences = {
    expr = builtins.fromJSON effect.idTokenAudiences;
    expected = [
      serverUrl
      "https://vault.example.com"
    ];
  };
}
