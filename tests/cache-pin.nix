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
  testSelectedOutputs =
    let
      expectedOutputs = builtins.getContext "${pkgs.openssl} ${pkgs.openssl.dev}";
      selectedOutputs = value: lib.intersectAttrs expectedOutputs (builtins.getContext value);
    in
    {
      expr = {
        script = selectedOutputs effect.effectScript;
        # NixBot builds inputDerivation on PRs. toJSON combines the string
        # contexts of its arguments without building or running the effect.
        inputs = effect.inputDerivation.drvAttrs |> builtins.toJSON |> selectedOutputs;
      };
      expected = {
        script = expectedOutputs;
        inputs = expectedOutputs;
      };
    };

  testCacheAudienceWithCallerAudiences = {
    expr = builtins.fromJSON effect.idTokenAudiences;
    expected = [
      serverUrl
      "https://vault.example.com"
    ];
  };
}
