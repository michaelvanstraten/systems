{ config, ... }:
let
  containerIp = "10.100.0.17";
  dataDir = "/tank/appdata/rustfs";
  apiPort = 9000;
  consolePort = 9001;
  secret = file: {
    sopsFile = file;
    restartUnits = [ "container@rustfs.service" ];
  };
in
{
  sops.secrets = {
    "rustfs/env" = secret ./admin.env // {
      format = "dotenv";
    };
    "rustfs/opentofu" = secret ./opentofu.yaml // {
      key = "secret_key";
    };
  };

  services.newt.blueprint.private-resources = {
    rustfs = {
      name = "RustFS";
      mode = "http";
      destination = containerIp;
      destination-port = apiPort;
      full-domain = "s3.vanstraten.cloud";
      ssl = true;
      scheme = "http";
    };
    rustfs-console = {
      name = "RustFS Console";
      mode = "http";
      destination = containerIp;
      destination-port = consolePort;
      full-domain = "rustfs.vanstraten.cloud";
      ssl = true;
      scheme = "http";
    };
  };

  # Never initialize a second, empty store if the ZFS dataset is missing.
  systemd.services."container@rustfs" = {
    after = [ "zfs-mount.service" ];
    unitConfig.AssertPathIsMountPoint = dataDir;
  };

  containers.rustfs = {
    localAddress = "${containerIp}/24";
    bindMounts = {
      "/var/lib/rustfs" = {
        hostPath = dataDir;
        isReadOnly = false;
      };
      "/run/secrets/rustfs/env" = {
        hostPath = config.sops.secrets."rustfs/env".path;
        isReadOnly = true;
      };
      "/run/secrets/rustfs/opentofu" = {
        hostPath = config.sops.secrets."rustfs/opentofu".path;
        isReadOnly = true;
      };
    };
    config = {
      imports = [ ../../../../modules/nixos/rustfs ];
      networking.firewall.allowedTCPPorts = [
        apiPort
        consolePort
      ];
      services.rustfs = {
        enable = true;
        environmentFile = "/run/secrets/rustfs/env";
        settings = {
          RUSTFS_ADDRESS = "0.0.0.0:${toString apiPort}";
          RUSTFS_CONSOLE_ENABLE = "true";
          RUSTFS_CONSOLE_ADDRESS = "0.0.0.0:${toString consolePort}";
        };
        buckets.opentofu.versioning = true;
        users.opentofu = {
          secretKeyFile = "/run/secrets/rustfs/opentofu";
          buckets.opentofu = "readWrite";
        };
      };
    };
  };
}
