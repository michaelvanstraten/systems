{ self, ... }:
{ pkgs, lib, ... }:
let
  packages = self.packages.${pkgs.stdenv.system};

  # Ask before any tool of a server that is not known to be read-only. The
  # last matching rule wins.
  askForExcept =
    server: readTools:
    [
      {
        action = "${server}_*";
        resource = "*";
        effect = "ask";
      }
    ]
    ++ map (tool: {
      action = "${server}_${tool}";
      resource = "*";
      effect = "allow";
    }) readTools;
in
{
  programs.opencode = {
    enableMcpIntegration = true;

    settings.permissions =
      askForExcept "bugzilla-mozilla-org" packages.mcp-bugzilla.tools.read
      ++ askForExcept "github" packages.github-mcp-server.tools.read;
  };

  programs.mcp = {
    enable = true;
    servers = {
      bugzilla-mozilla-org = {
        enabled = false;
        command = lib.getExe packages.mcp-bugzilla;
        args = [
          "--transport"
          "stdio"
          "--bugzilla-server"
          "https://bugzilla.mozilla.org/"
        ];
      };
      anki = {
        enabled = false;
        url = "http://127.0.0.1:3141";
      };
      github = {
        enabled = false;
        command = lib.getExe packages.github-mcp-server;
        args = [ "stdio" ];
      };
    };
  };
}
