{ config, ... }:
{
  sops.secrets."olm/env" = { };

  services.olm = {
    enable = true;
    environmentFile = config.sops.secrets."olm/env".path;
    settings."override-dns" = true;
  };

  services.resolved.enable = true;
  security.polkit.enable = true;

  services.alloy.enable = true;

  systemd.services.alloy = {
    after = [ "olm.service" ];
    wants = [ "olm.service" ];
  };

  services.prometheus.exporters.zfs = {
    enable = true;
    listenAddress = "127.0.0.1";
  };

  services.alloy.extraConfig = ''
    prometheus.scrape "zfs" {
      targets         = [{ __address__ = "127.0.0.1:${toString config.services.prometheus.exporters.zfs.port}" }]
      forward_to      = [prometheus.remote_write.default.receiver]
      scrape_interval = "30s"
    }
  '';
}
