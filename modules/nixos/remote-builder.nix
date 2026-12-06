{ self, nixpkgs, ... }:
{ config, lib, ... }:
let
  # Define the configuration options for the module
  cfg = config.nix.remoteBuilder;

  hosts = builtins.attrValues self.darwinConfigurations;
  collect =
    path:
    hosts
    |> builtins.map (
      h:
      let
        r = builtins.tryEval (lib.attrsets.getAttrFromPath path h);
      in
      if r.success then r.value else null
    )
    |> builtins.filter (v: v != null);

  extraPublicKeyFiles = collect [
    "config"
    "nix"
    "autoDiscoverBuildMachines"
    "sshPublicKeyFile"
  ];
in
{
  options.nix.remoteBuilder = {
    enable = lib.mkEnableOption "Enable remote builder functionality";

    supportedFeatures = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "kvm"
        "big-parallel"
      ];
      description = ''
        A list of features supported by this builder. The builder will
        be ignored for derivations that require features not in this
        list.
      '';
    };

    publicHostKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        The (base64-encoded) public SSH host key of this builder, calculated
        via {command}`base64 -w0 /etc/ssh/ssh_host_ed25519_key.pub`. If null,
        clients fall back to their regular known-hosts file.
      '';
    };

    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        List of SSH public keys authorized to access the remote builder.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # assertions = [
    #   {
    #     assertion = config.services.tailscale.enable;
    #     message = "The remote builder system assumes you are using Tailscale as an overlay network";
    #   }
    # ];
    #
    # Enable the remote builder by default if the module is enabled
    nix.settings.trusted-users = [ "nixremote" ];

    # Define the nixremote user
    users.users."nixremote" = {
      isNormalUser = true;
      hashedPassword = "!";
      group = "nixremote";
      openssh.authorizedKeys.keys = cfg.authorizedKeys;
      openssh.authorizedKeys.keyFiles = extraPublicKeyFiles;
    };

    # Define the nixremote group
    users.groups."nixremote" = { };
  };
}
