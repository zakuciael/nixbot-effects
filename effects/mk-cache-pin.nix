{
  lib,
  mkEffect,
  niks3 ? throw "mkCachePin: set clientPackage because nixpkgs does not provide niks3",
  nix,
}:
let
  inherit (lib)
    assertMsg
    concatMapAttrsStringSep
    escapeShellArgs
    getBin
    getExe
    isDerivation
    unique
    ;
in

# Each pin names one derivation output. Keep its Nix string context so
# NixBot realises the selected output before the effect runs.
{
  serverUrl,
  pins,
  clientPackage ? niks3,
  name ? "cache-pin",
  inputs ? [ ],
  idTokenAudiences ? [ ],
  ...
}@args:
let
  # niks3 parses the token command itself after the effect shell parses it.
  tokenCommand = escapeShellArgs [
    "nixbot-id-token"
    serverUrl
    "--json"
  ];

  push =
    pin: output:
    # The client joins pin names as URL path segments.
    assert assertMsg (
      builtins.match "[a-zA-Z0-9._-]{1,256}" pin != null && pin != "." && pin != ".."
    ) "mkCachePin: invalid pin name '${pin}'";
    assert assertMsg (isDerivation output)
      "mkCachePin: '${pin}' must be a derivation or a selected output";
    escapeShellArgs [
      (getExe clientPackage)
      "push"
      "--server-url"
      serverUrl
      "--auth-token-script"
      tokenCommand
      "--pin"
      pin
      output
    ]
    + " || exit $?";
in
assert assertMsg (
  builtins.isString serverUrl && serverUrl != ""
) "mkCachePin: serverUrl must be a non-empty string";
assert assertMsg (
  builtins.isAttrs pins && pins != { } && !isDerivation pins
) "mkCachePin: pins must be a non-empty attribute set";
mkEffect (
  removeAttrs args [
    "serverUrl"
    "pins"
    "clientPackage"
  ]
  // {
    inherit name;
    # The upstream client calls nix path-info to enumerate the closure.
    inputs = [ (getBin nix) ] ++ inputs;
    idTokenAudiences = unique ([ serverUrl ] ++ idTokenAudiences);
    effectScript = concatMapAttrsStringSep "\n" push pins;
  }
)
