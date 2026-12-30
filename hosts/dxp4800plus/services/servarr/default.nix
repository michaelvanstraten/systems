{ config, lib, ... }:
let
  hostConfig = config;
  containerIp = "10.100.0.5";
  cfg = config.containers.servarr.config;
  sabnzbdIp = "10.100.0.15";
  sabnzbdCfg = config.containers.sabnzbd.config;
  vpn = config.networking.airvpn;
  mediaDir = "/srv/media";
  downloadDir = "${mediaDir}/downloads";
  usenetDir = "${downloadDir}/usenet";
  mediaGid = 1500;
  torrentPort = 50475;
  qbittorrentExporterPort = 8090;
  tdarrMachines =
    import ../tdarr/nodes.nix
    |> builtins.attrValues
    |> builtins.filter (node: node.olmFile != null)
    |> map (node: (lib.importJSON node.olmFile).niceId_unencrypted);
  ignoreDerivatives =
    package:
    package.overrideAttrs (prev: {
      patches = (prev.patches or [ ]) ++ [ ./ignore-streaming-derivatives.patch ];
    });
in
{
  networking.airvpn.clients.servarr.forwardedPort = torrentPort;
  networking.airvpn.clients.sabnzbd = { };

  sops.secrets."qbittorrent/api-key" = { };
  sops.secrets."sabnzbd/api-key" = { };
  sops.secrets."sabnzbd/nzb-key" = { };
  sops.secrets."eweka/username" = { };
  sops.secrets."eweka/password" = { };

  sops.templates."qbittorrent-exporter.env".content = ''
    QBITTORRENT_API_KEY=${config.sops.placeholder."qbittorrent/api-key"}
  '';

  services.alloy.extraConfig = ''
    prometheus.scrape "qbittorrent" {
      targets         = [{ __address__ = "${containerIp}:${toString qbittorrentExporterPort}" }]
      forward_to      = [prometheus.remote_write.default.receiver]
      scrape_interval = "30s"
    }
  '';

  sops.templates."qBittorrent.conf" = {
    mode = "0444";
    content = ''
      [BitTorrent]
      Session\DefaultSavePath=${downloadDir}
      Session\TempPath=${downloadDir}/incomplete
      Session\TempPathEnabled=true
      Session\Port=${toString torrentPort}
      Session\UseRandomPort=false
      Session\QueueingSystemEnabled=true
      Session\MaxActiveDownloads=5
      Session\MaxActiveUploads=-1
      Session\MaxActiveTorrents=-1
      Session\IgnoreSlowTorrentsForQueueing=true
      Session\SlowTorrentsDownloadRate=10

      [Preferences]
      WebUI\LocalHostAuth=false
      WebUI\AuthSubnetWhitelistEnabled=true
      WebUI\AuthSubnetWhitelist=10.100.0.0/24
      WebUI\APIKey=${config.sops.placeholder."qbittorrent/api-key"}
    '';
  };

  sops.templates."sabnzbd.ini" = {
    mode = "0444";
    content = ''
      [misc]
      api_key = ${config.sops.placeholder."sabnzbd/api-key"}
      nzb_key = ${config.sops.placeholder."sabnzbd/nzb-key"}

      [servers]
      [[eweka]]
      username = "${config.sops.placeholder."eweka/username"}"
      password = "${config.sops.placeholder."eweka/password"}"
    '';
  };

  services.newt.blueprint = {
    private-resources = {
      qbittorrent = {
        name = "qBittorrent";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.qbittorrent.webuiPort;
        full-domain = "qbittorrent.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      sabnzbd = {
        name = "SABnzbd";
        mode = "http";
        destination = sabnzbdIp;
        destination-port = sabnzbdCfg.services.sabnzbd.settings.misc.port;
        full-domain = "sabnzbd.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      sonarr = {
        name = "Sonarr";
        machines = tdarrMachines;
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.sonarr.settings.server.port;
        full-domain = "sonarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      radarr = {
        name = "Radarr";
        machines = tdarrMachines;
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.radarr.settings.server.port;
        full-domain = "radarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      lidarr = {
        name = "Lidarr";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.lidarr.settings.server.port;
        full-domain = "lidarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      prowlarr = {
        name = "Prowlarr";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.prowlarr.settings.server.port;
        full-domain = "prowlarr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
      seerr = {
        name = "seerr";
        mode = "http";
        destination = containerIp;
        destination-port = cfg.services.seerr.port;
        full-domain = "seerr.vanstraten.cloud";
        ssl = true;
        scheme = "http";
      };
    };
  };

  containers.servarr = {
    localAddress = "${containerIp}/24";

    bindMounts = {
      "/run/secrets/qBittorrent.conf" = {
        hostPath = config.sops.templates."qBittorrent.conf".path;
        isReadOnly = true;
      };
      "/run/secrets/qbittorrent-exporter.env" = {
        hostPath = config.sops.templates."qbittorrent-exporter.env".path;
        isReadOnly = true;
      };

      "/var/lib/qBittorrent" = {
        hostPath = "/tank/appdata/qbittorrent";
        isReadOnly = false;
      };
      "/var/lib/sonarr" = {
        hostPath = "/tank/appdata/sonarr";
        isReadOnly = false;
      };
      "/var/lib/radarr" = {
        hostPath = "/tank/appdata/radarr";
        isReadOnly = false;
      };
      "/var/lib/lidarr" = {
        hostPath = "/tank/appdata/lidarr";
        isReadOnly = false;
      };
      "/var/lib/prowlarr" = {
        hostPath = "/tank/appdata/prowlarr";
        isReadOnly = false;
      };
      "/var/lib/private/seerr" = {
        hostPath = "/tank/appdata/seerr";
        isReadOnly = false;
      };

      ${mediaDir} = {
        hostPath = "/tank/media";
        isReadOnly = false;
      };
    };

    config =
      { config, pkgs, ... }:
      let
        mkAuthEnv =
          app:
          pkgs.writeText "${app}-auth.env" ''
            ${lib.toUpper app}__AUTH__METHOD=External
            ${lib.toUpper app}__AUTH__REQUIRED=DisabledForLocalAddresses
          '';
      in
      {
        users.groups.media.gid = mediaGid;

        users.users = {
          qbittorrent.extraGroups = [ "media" ];
          sonarr.extraGroups = [ "media" ];
          radarr.extraGroups = [ "media" ];
          lidarr.extraGroups = [ "media" ];
        };

        systemd.tmpfiles.settings."10-servarr-media" =
          lib.genAttrs
            [
              mediaDir
              downloadDir
              "${downloadDir}/incomplete"
              "${mediaDir}/Shows"
              "${mediaDir}/Movies"
              "${mediaDir}/Music"
            ]
            (_: {
              d = {
                user = "root";
                group = "media";
                mode = "2775";
              };
            });

        services = {
          qbittorrent = {
            enable = true;
            openFirewall = true;
            group = "media";
            configFile = "/run/secrets/qBittorrent.conf";
          };
          sonarr = {
            enable = true;
            package = ignoreDerivatives pkgs.sonarr;
            openFirewall = true;
            environmentFiles = [ (mkAuthEnv "sonarr") ];
          };
          radarr = {
            enable = true;
            package = ignoreDerivatives pkgs.radarr;
            openFirewall = true;
            environmentFiles = [ (mkAuthEnv "radarr") ];
          };
          lidarr = {
            enable = true;
            openFirewall = true;
            environmentFiles = [ (mkAuthEnv "lidarr") ];
            package = pkgs.lidarr.overrideAttrs (prev: {
              patches = (prev.patches or [ ]) ++ [
                ./lidarr-match-album-titles-without-artist-name.patch
                ./lidarr-require-all-secondary-types-allowed.patch
              ];
            });
          };
          prowlarr = {
            enable = true;
            openFirewall = true;
            environmentFiles = [ (mkAuthEnv "prowlarr") ];
          };
          flaresolverr = {
            enable = true;
          };
          unpackerr = {
            enable = true;
            group = "media";
            settings = {
              sonarr = [
                {
                  api_key = "cfaf38ec54a84c62a9c1e88225866068";
                  url = "http://127.0.0.1:${builtins.toString config.services.sonarr.settings.server.port}";
                }
              ];
              radarr = [
                {
                  api_key = "cf304584f20e45c9a5f308f5580d236d";
                  url = "http://127.0.0.1:${builtins.toString config.services.radarr.settings.server.port}";
                }
              ];
            };
          };
          seerr = {
            enable = true;
            openFirewall = true;
          };
        };

        systemd.services =
          lib.genAttrs [ "qbittorrent" "sonarr" "radarr" "lidarr" ] (_: {
            serviceConfig.UMask = lib.mkForce "0002";
          })
          // {
            qbittorrent-exporter = {
              wantedBy = [ "multi-user.target" ];
              after = [ "qbittorrent.service" ];
              environment = {
                QBITTORRENT_BASE_URL = "http://127.0.0.1:${toString config.services.qbittorrent.webuiPort}";
                EXPORTER_PORT = toString qbittorrentExporterPort;
                # Tracker metrics are labelled with the announce URL, which
                # contains the passkey on private trackers.
                ENABLE_TRACKER = "false";
              };
              serviceConfig = {
                ExecStart = lib.getExe pkgs.prometheus-qbittorrent-exporter;
                EnvironmentFile = "/run/secrets/qbittorrent-exporter.env";
                DynamicUser = true;
                Restart = "always";
              };
            };
          };

        networking = {
          nameservers = [ vpn.dns ];

          hosts = {
            ${lib.head (lib.splitString "/" hostConfig.containers.jellyfin.localAddress)} = [
              "jellyfin.vanstraten.cloud"
            ];
          };

          firewall = {
            allowedTCPPorts = [
              torrentPort
              qbittorrentExporterPort
            ];
            allowedUDPPorts = [ torrentPort ];
          };
        };

        system.stateVersion = lib.mkForce "26.05";
      };
  };

  containers.sabnzbd = {
    localAddress = "${sabnzbdIp}/24";

    bindMounts = {
      "/run/secrets/sabnzbd.ini" = {
        hostPath = config.sops.templates."sabnzbd.ini".path;
        isReadOnly = true;
      };

      "/var/lib/sabnzbd" = {
        hostPath = "/tank/appdata/sabnzbd";
        isReadOnly = false;
      };

      ${downloadDir} = {
        hostPath = "/tank/media/downloads";
        isReadOnly = false;
      };
    };

    config = {
      nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "unrar";

      users.groups.media.gid = mediaGid;

      systemd.tmpfiles.settings."10-sabnzbd-downloads" =
        lib.genAttrs
          [
            usenetDir
            "${usenetDir}/incomplete"
            "${usenetDir}/complete"
            # SABnzbd only creates a category folder with its first download,
            # and the *arrs report a missing one as a health issue.
            "${usenetDir}/complete/tv"
            "${usenetDir}/complete/movies"
            "${usenetDir}/complete/music"
          ]
          (_: {
            d = {
              user = "root";
              group = "media";
              mode = "2775";
            };
          });

      services.sabnzbd = {
        enable = true;
        openFirewall = true;
        group = "media";
        # SABnzbd keeps runtime state in its config, like the paused state or
        # detected ports. Settings below still override it on every start.
        allowConfigWrite = true;
        secretFiles = [ "/run/secrets/sabnzbd.ini" ];
        settings = {
          misc = {
            # TODO: Drop once the module's default catches up with SABnzbd 5,
            # which otherwise reruns conversion 5 and pins pipelining to 1.
            config_conversion_version = 5;
            host = "0.0.0.0";
            host_whitelist = "sabnzbd.vanstraten.cloud";
            # Pangolin controls access to the web UI, so a public address in
            # X-Forwarded-For must not lock it out.
            verify_xff_header = false;
            cache_limit = "1G";
            download_dir = "${usenetDir}/incomplete";
            complete_dir = "${usenetDir}/complete";
            # SABnzbd resets its umask to 077 when daemonizing, so a systemd
            # UMask would not make completed downloads writable for the *arrs.
            permissions = "775";
          };
          servers.eweka = {
            name = "eweka";
            displayname = "Eweka";
            host = "news.eweka.nl";
            connections = 20;
            # TODO: Drop once the module stops writing its null default as
            # "None", which SABnzbd reads as an expiry date that has passed.
            expire_date = "";
          };
          # Defining "*" stops SABnzbd from adding its default categories.
          categories = {
            "*" = {
              order = 0;
              pp = 3;
              script = "None";
              priority = 0;
            };
            tv = {
              order = 1;
              dir = "tv";
            };
            movies = {
              order = 2;
              dir = "movies";
            };
            music = {
              order = 3;
              dir = "music";
            };
          };
        };
      };

      networking.nameservers = [ vpn.dns ];

      system.stateVersion = lib.mkForce "26.11";
    };
  };
}
