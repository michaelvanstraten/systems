{ config, lib, ... }:
let
  containerIp = "10.100.0.16";
  cfg = config.containers.tdarr.config;
  mediaDir = "/srv/media";
  mediaGid = 1500;
  tdarrStateDir = "/var/lib/tdarr";
  serverEnvFile = "/run/secrets/tdarr/server-env";
in
{
  sops.secrets."tdarr/server-env" = {
    sopsFile = ./server.env;
    format = "dotenv";
    restartUnits = [ "container@tdarr.service" ];
  };

  services.newt.blueprint = {
    private-resources = {
      tdarr = {
        name = "Tdarr";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.tdarr.server.webUIPort;
        full-domain = "tdarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      tdarr-api = {
        name = "Tdarr API";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.tdarr.server.serverPort;
        full-domain = "api.tdarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
    };
  };

  containers.tdarr = {
    localAddress = "${containerIp}/24";

    bindMounts = {
      ${mediaDir} = {
        hostPath = "/tank/media";
        isReadOnly = false;
      };

      ${tdarrStateDir} = {
        hostPath = "/tank/appdata/tdarr";
        isReadOnly = false;
      };

      ${serverEnvFile} = {
        hostPath = config.sops.secrets."tdarr/server-env".path;
        isReadOnly = true;
      };
    };

    config =
      { config, ... }:
      {
        systemd.tmpfiles.settings."10-tdarr-cache" = {
          # Shared with the remote nodes through Samba, which writes as group
          # media.
          "${tdarrStateDir}/cache" = {
            d = {
              group = "media";
              mode = "2775";
              user = config.services.tdarr.user;
            };
          };
        };

        nixpkgs.config.allowUnfreePredicate =
          pkg:
          builtins.elem (lib.getName pkg) [
            "tdarr-node"
            "tdarr-server"
          ];

        users.groups.media.gid = mediaGid;
        users.users.tdarr.extraGroups = [ "media" ];
        services.tdarr = {
          libraryDir = [ mediaDir ];
          server = {
            enable = true;
            openFirewall = true;
            auth.enable = true;
            environmentFile = serverEnvFile;
          };
        };

        # The server cannot replace itself in the Nix store, and an update
        # would break the version match with the nodes anyway.
        systemd.services.tdarr-server.environment.enableAutoUpdater = "false";
      };
  };
}
