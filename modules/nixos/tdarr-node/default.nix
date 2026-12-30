{ nixos-unstable-small, ... }:
{
  config,
  lib,
  options,
  pkgs,
  utils,
  ...
}:
let
  nodeName = "dxp4800plus";
  node = config.services.tdarr.nodes.${nodeName};

  # TODO: this is a DHCP lease; switch to a name once the NAS has a stable one.
  server = "10.238.31.247";

  # Mounted at the paths the server uses: flows refer to them literally, and
  # Tdarr's path translators only rewrite the paths of the files it hands out.
  shares = {
    "/srv/media" = "Media";
    "/var/lib/tdarr/cache" = "tdarr-cache";
  };

  # Tdarr refuses nodes whose version differs from the server's, so the node
  # comes from the nixpkgs the server is built from, not from the importing
  # system's.
  serverPkgs = import nixos-unstable-small {
    inherit (pkgs.stdenv.hostPlatform) system;
    overlays = [ (import ../../../packages/handbrake-overlay.nix) ];
    config.allowUnfreePredicate =
      pkg:
      builtins.elem (lib.getName pkg) [
        "makemkv"
        "tdarr-node"
      ];
  };

  tdarr-iso-to-mkv = serverPkgs.callPackage ../../../packages/tdarr-iso-to-mkv { };

  makemkvStateDir = "${config.services.tdarr.dataDir}/.MakeMKV";

  automounts = map (path: "${utils.escapeSystemdPath path}.automount") (lib.attrNames shares);
in
{
  config = lib.mkMerge [
    {
      services.tdarr.nodes.${nodeName} = {
        enable = lib.mkDefault false;
        package = serverPkgs.tdarr.node;
        serverURL = "http://${server}:${toString node.serverPort}";
        serverIP = server;
        environmentFile = config.sops.secrets."tdarr/node-env".path;
      };
    }

    (lib.mkIf node.enable {
      services.tdarr.libraryDir = lib.attrNames shares;

      fileSystems = lib.mapAttrs (_: share: {
        device = "//${server}/${share}";
        fsType = "cifs";
        options = [
          "credentials=${config.sops.secrets."tdarr/smb-credentials".path}"
          "uid=${config.services.tdarr.user}"
          "gid=${config.services.tdarr.group}"
          "_netdev"
          "noauto"
          "x-systemd.automount"
          "x-systemd.mount-timeout=30s"
        ];
      }) shares;

      # The flows call the helper by this path.
      environment.systemPackages = [ tdarr-iso-to-mkv ];

      systemd.tmpfiles.settings."10-tdarr-makemkv".${makemkvStateDir}.d = {
        inherit (config.services.tdarr) user group;
        mode = "0750";
      };

      systemd.services."tdarr-node-${nodeName}" = {
        # Started before the automounts exist, the unit would bind the empty
        # mount points into its namespace and transcode onto the local disk.
        requires = automounts;
        after = automounts;

        # The node cannot replace itself in the Nix store. With the updater
        # off it exits on a version mismatch with the server.
        environment.enableAutoUpdater = "false";

        # MakeMKV keeps its settings and disc database in the home directory,
        # which the unit otherwise mounts read-only.
        serviceConfig.ReadWritePaths = [ makemkvStateDir ];
      };
    })

    # The same guard as in modules/shared/sops.nix: not every system importing
    # this module has sops-nix.
    (lib.optionalAttrs (options ? sops) (
      lib.mkIf node.enable {
        sops.secrets = {
          "tdarr/node-env".restartUnits = [ "tdarr-node-${nodeName}.service" ];
          "tdarr/smb-credentials" = { };
        };
      }
    ))
  ];
}
