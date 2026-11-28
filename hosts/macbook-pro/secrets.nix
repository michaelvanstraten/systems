{ sops-nix, ... }:
{ config, ... }:
{
  imports = [
    sops-nix.darwinModules.sops
  ];

  sops.defaultSopsFile = ./secrets.yaml;
  sops.secrets = {
    "nixremote" = {
      sopsFile = ./nixremote;
      format = "binary";
    };
    "bugzilla/api-key".owner = config.system.primaryUser;
    "github/mcp-token".owner = config.system.primaryUser;
  };
}
