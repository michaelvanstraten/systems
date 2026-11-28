{
  github-mcp-server,
  jq,
  lib,
  symlinkJoin,
}:

let
  tools = import ./tools.nix;
in
symlinkJoin {
  name = "github-mcp-server-${github-mcp-server.version}";
  paths = [ github-mcp-server ];

  nativeBuildInputs = [ jq ];

  postBuild = ''
    sh ${./check-tools.sh} $out/bin/github-mcp-server ${lib.escapeShellArgs tools.read}
  '';

  passthru = { inherit tools; };

  inherit (github-mcp-server) meta;
}
