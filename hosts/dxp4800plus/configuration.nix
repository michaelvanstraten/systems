{
  self,
  home-manager,
  sops-nix,
  ...
}:
{ config, pkgs, ... }:
{
  imports = [
    home-manager.nixosModules.home-manager
    self.nixosModules.all
    self.sharedModules.all
    sops-nix.nixosModules.sops
    ./airvpn.nix
    ./networking.nix
    ./services/jellyfin.nix
    ./services/monero.nix
    ./services/navidrome.nix
    (self.lib.mkModule ./services/newt.nix { })
    ./services/proxy-sidecar.nix
    ./services/servarr
    ./services/monitoring
    ./services/rustfs
    ./services/disk-monitoring.nix
    ./services/nextcloud
    ./services/paperless
    ./services/samba.nix
    ./services/tdarr
    ./services/sanoid.nix
    ./services/vaultwarden
    ./services/immich.nix
  ];

  system.stateVersion = "25.11";

  internal.sshAccess.enable = true;

  networking = {
    hostId = "4831eedc"; # Required for ZFS
    hostName = "dxp4800plus";
  };

  time.timeZone = "Europe/Berlin";

  console.keyMap = "de";

  boot = {
    loader = {
      efi.canTouchEfiVariables = true;
      systemd-boot.enable = true;
      systemd-boot.configurationLimit = 32;
    };

    zfs.extraPools = [ "tank" ];
    zfs.forceImportRoot = false;
  };

  users.users.michael = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8OCYTaHjQy7Y7bRmxzVwNBgnD9P21UQPzVpJ3NKwVV"
    ];
  };

  security.sudo.wheelNeedsPassword = false;

  sops.defaultSopsFile = ./secrets.yaml;

  services = {
    openssh.enable = true;

    tailscale = {
      enable = true;
      useRoutingFeatures = "both";
      extraSetFlags = [ "--advertise-exit-node" ];
      extraUpFlags = [
        "--advertise-exit-node"
        "--advertise-tags=tag:server"
      ];
    };

    zfs.autoScrub.enable = true;

    fwupd.enable = true;
  };

  nix.remoteBuilder = {
    enable = true;
    publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSU1vWktwODhsYXhCWXNjS3RtMmFEbTRFUHIzaW9tTkpHYWZlUHBPR1N5ZjYgcm9vdEBkeHA0ODAwcGx1cwo=";
    supportedFeatures = [
      "kvm"
      "big-parallel"
    ];
  };

  services.alloy =
    let
      inherit (pkgs.lib) head splitString;
      containerIp = head (splitString "/" config.containers."monitoring".localAddress);
    in
    {
      enable = true;
      lokiUrl = "http://${containerIp}:3100/loki/api/v1/push";
      prometheusUrl = "http://${containerIp}:3200/api/v1/write";
    };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    users.michael = self.lib.mkModule ./home.nix { };
  };
}
