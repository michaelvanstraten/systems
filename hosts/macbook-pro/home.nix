{ self, ... }:
{
  config,
  osConfig,
  pkgs,
  ...
}:
{
  imports = [ self.homeModules.all ];

  home.stateVersion = "24.05";
  home.sessionPath = [
    "$HOME/.cargo/bin/"
    "$HOME/.mozbuild/clang/bin/"
  ];

  nixpkgs.config.allowUnfree = true;

  programs = {
    alacritty = {
      enable = true;
      package = null;
    };
    git = {
      enable = true;
      signing.key = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";
      signing.signByDefault = true;
    };
    jupyterlab.enable = true;
    karabiner-elements.enable = false;
    lazygit.enable = true;
    mach.enable = true;
    nixvim = {
      enable = true;
      plugins.typst-preview.enable = true;
      plugins.lean.enable = true;
      lsp.servers = {
        tinymist.enable = true;
        helm_ls.enable = true;
        terraform_ls.enable = true;
        julials.enable = true;
      };
      dependencies.lean.enable = false;
    };
    tmux.enable = true;
    fish.enable = true;
    starship.enable = true;
    opencode.enable = true;
    mcp.servers = {
      bugzilla-mozilla-org.env.BUGZILLA_API_KEY.file = osConfig.sops.secrets."bugzilla/api-key".path;
      github.env.GITHUB_PERSONAL_ACCESS_TOKEN.file = osConfig.sops.secrets."github/mcp-token".path;
    };
  };

  targets.darwin = {
    defaults."com.apple.dock".persistent-apps = config.lib.darwin.mkPersistentApps [
      "/System/Applications/Mail.app/"
      "/Applications/Signal.app/"
      "/System/Applications/Messages.app/"
      "/Applications/WhatsApp.app/"
      "/System/Applications/Reminders.app/"
      "/System/Applications/Calendar.app/"
      "/Applications/Alacritty.app/"
      "/Applications/Nix Apps/Firefox.app/"
      "/Applications/Firefox Enterprise.app/"
      "/Applications/Bitwarden.app/"
      "/System/Applications/System Settings.app/"
    ];

    defaultbrowser = "firefox";
  };
}
