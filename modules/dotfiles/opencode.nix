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

    context = ''
      ## Code Structure

      Order the items in a module by importance to the reader, not by
      dependency order. If a Rust module primarily declares and exposes one
      type, that type and its impl come first, followed by supporting types
      and internal helper functions. Keeping each struct next to its impl is
      fine.

      ## Comments, Documentation and Commit Bodies

      Think about what information the reader actually needs when writing
      comments, documentation or commit bodies. Less is often more, because
      no one likes to search through a wall of text. This does not mean
      cutting sentences short: unless instructed otherwise, write proper,
      natural language that is pleasant to read.

      Comments on internal interfaces are only needed when something requires
      a justification. If the justification is that the current solution is
      not great, write a `TODO:` that says why.

      ## Running into Issues

      If implementing a plan would require a hacky workaround, stop and
      report back to me unless explicitly told otherwise. This usually means
      the plan or the initial design needs to be adjusted.

      Giving up is also fine, for example on tests that will not pass or a
      linter that fails for an unexpected reason. Use your judgment and report
      back; I might have a very simple solution.

      ## Rust

      Use `Result::expect` where an error cannot occur in practice. For
      example, serializing almost any struct with `serde_json::to_string`
      never fails even though the function returns a `Result`. This avoids
      convoluted logic for error cases that can never happen.

      The message passed to `expect` states why this cannot panic, not what
      went wrong. If you expect it to fail, do not use `expect`.

      Fields of type `Option<T>` on a struct deriving `Deserialize` do not
      need `#[serde(default)]`; serde already treats a missing field as
      `None`. The exception is a field with `#[serde(deserialize_with = ...)]`
      (or `with`), where a missing field is an error unless
      `#[serde(default)]` is added.
    '';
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
      playwright = {
        enabled = true;
        command = lib.getExe pkgs.playwright-mcp;
        args = [
          "--headless"
          "--isolated"
        ];
      };
    };
  };
}
