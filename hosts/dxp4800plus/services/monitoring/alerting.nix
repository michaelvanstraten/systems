{ ... }:
let
  recipient = "michael@vanstraten.de";

  # Builds a Grafana-managed rule that evaluates an instant query (A) and
  # fires for every series where the threshold (B) holds.
  mkRule =
    {
      uid,
      title,
      expr,
      summary,
      op ? "gt",
      threshold ? 0,
      for ? "0s",
      severity ? "warning",
      datasource ? "prometheus",
      labels ? { },
    }:
    {
      inherit uid title for;
      condition = "B";
      data = [
        {
          refId = "A";
          datasourceUid = datasource;
          relativeTimeRange = {
            from = 600;
            to = 0;
          };
          model = {
            refId = "A";
            inherit expr;
          }
          // (if datasource == "loki" then { queryType = "instant"; } else { instant = true; });
        }
        {
          refId = "B";
          datasourceUid = "__expr__";
          model = {
            refId = "B";
            type = "threshold";
            expression = "A";
            conditions = [
              {
                evaluator = {
                  type = op;
                  params = [ threshold ];
                };
              }
            ];
          };
        }
      ];
      noDataState = "OK";
      execErrState = "Error";
      labels = {
        inherit severity;
      }
      // labels;
      annotations = { inherit summary; };
    };

  # Rules that fire on a one-off event rather than an ongoing condition. They
  # resolve on their own once the event leaves the query window, so they are
  # routed to a receiver that doesn't send a misleading "resolved" email.
  event = {
    kind = "event";
  };

  mkGroup = name: rules: {
    orgId = 1;
    inherit name rules;
    folder = "Infrastructure";
    interval = "1m";
  };
in
{
  services.grafana.provision.alerting = {
    contactPoints.settings = {
      apiVersion = 1;
      contactPoints = [
        {
          orgId = 1;
          name = "email";
          receivers = [
            {
              uid = "email";
              type = "email";
              settings.addresses = recipient;
            }
          ];
        }
        {
          orgId = 1;
          name = "email-events";
          receivers = [
            {
              uid = "email-events";
              type = "email";
              settings.addresses = recipient;
              disableResolveMessage = true;
            }
          ];
        }
      ];
    };

    policies.settings = {
      apiVersion = 1;
      policies = [
        {
          orgId = 1;
          receiver = "email";
          group_by = [
            "grafana_folder"
            "alertname"
          ];
          group_wait = "30s";
          group_interval = "5m";
          repeat_interval = "12h";
          routes = [
            {
              receiver = "email-events";
              object_matchers = [
                [
                  "kind"
                  "="
                  "event"
                ]
              ];
            }
          ];
        }
      ];
    };

    rules.settings = {
      apiVersion = 1;
      groups = [
        (mkGroup "hosts" [
          (mkRule {
            uid = "host-not-reporting";
            title = "Host not reporting";
            # Alloy pushes its metrics, so a dead host doesn't report `up == 0`;
            # its series just go stale. Compare against hosts seen recently.
            expr = ''
              group by (host) (max_over_time(up{job="integrations/unix"}[7d]))
                unless on (host) up{job="integrations/unix"}
            '';
            for = "1m";
            severity = "critical";
            summary = "{{ $labels.host }} has not sent any metrics for over 5 minutes";
          })
          (mkRule {
            uid = "high-memory-usage";
            title = "High memory usage";
            # ZFS ARC counts as used memory but shrinks under pressure.
            expr = ''
              100 * (1 - (
                node_memory_MemAvailable_bytes
                  + (clamp_min(node_zfs_arc_size - node_zfs_arc_c_min, 0) or node_memory_MemTotal_bytes * 0)
              ) / node_memory_MemTotal_bytes)
            '';
            threshold = 90;
            for = "15m";
            summary = ''Memory usage on {{ $labels.host }} is {{ printf "%.0f" $values.A.Value }}% (excluding ZFS ARC)'';
          })
          (mkRule {
            uid = "oom-kill";
            title = "Out-of-memory kill";
            expr = "increase(node_vmstat_oom_kill[10m])";
            labels = event;
            summary = "The kernel on {{ $labels.host }} killed a process because it ran out of memory";
          })
          (mkRule {
            uid = "systemd-unit-failed";
            title = "Systemd unit failed";
            datasource = "loki";
            # Reads the journal so units inside containers are covered too.
            expr = ''
              sum by (host, failed_unit) (
                count_over_time(
                  {job="systemd-journal", unit="init.scope"}
                    |= "Failed with result"
                    | regexp `^(?P<failed_unit>\S+): Failed with result`
                    | failed_unit != "nixos-rebuild-switch-to-configuration.service"
                  [10m]
                )
              )
            '';
            labels = event;
            summary = "{{ $labels.failed_unit }} failed on {{ $labels.host }}";
          })
          (mkRule {
            uid = "filesystem-almost-full";
            title = "Filesystem almost full";
            expr = ''
              100 * (1
                - node_filesystem_avail_bytes{fstype=~"vfat|ext4|xfs|btrfs"}
                / node_filesystem_size_bytes{fstype=~"vfat|ext4|xfs|btrfs"})
            '';
            threshold = 85;
            for = "15m";
            summary = ''{{ $labels.mountpoint }} on {{ $labels.host }} is {{ printf "%.0f" $values.A.Value }}% full'';
          })
        ])

        (mkGroup "storage" [
          (mkRule {
            uid = "zfs-pool-almost-full";
            title = "ZFS pool almost full";
            expr = "100 * zfs_pool_allocated_bytes / zfs_pool_size_bytes";
            threshold = 85;
            for = "15m";
            summary = ''ZFS pool {{ $labels.pool }} on {{ $labels.host }} is {{ printf "%.0f" $values.A.Value }}% full'';
          })
          (mkRule {
            uid = "zfs-pool-unhealthy";
            title = "ZFS pool unhealthy";
            expr = ''max by (host, zpool, state) (node_zfs_zpool_state{state!="online"})'';
            severity = "critical";
            summary = "ZFS pool {{ $labels.zpool }} on {{ $labels.host }} is {{ $labels.state }}";
          })
          (mkRule {
            uid = "disk-smart-failed";
            title = "Disk failed SMART check";
            expr = "smartctl_device_smart_status";
            op = "lt";
            threshold = 1;
            severity = "critical";
            summary = "{{ $labels.device }} on {{ $labels.host }} failed its SMART health check";
          })
          (mkRule {
            uid = "disk-media-errors";
            title = "Disk reporting bad sectors";
            expr = ''
              sum by (host, device) (smartctl_device_attribute{
                attribute_name=~"Reallocated_Sector_Ct|Current_Pending_Sector|Offline_Uncorrectable",
                attribute_value_type="raw"
              })
                or sum by (host, device) (smartctl_device_media_errors)
            '';
            summary = "{{ $labels.device }} on {{ $labels.host }} reports {{ $values.A.Value }} bad sectors or media errors";
          })
          (mkRule {
            uid = "nvme-critical-warning";
            title = "NVMe critical warning";
            expr = "smartctl_device_critical_warning";
            severity = "critical";
            summary = "{{ $labels.device }} on {{ $labels.host }} raised NVMe critical warning {{ $values.A.Value }}";
          })
          (mkRule {
            uid = "hdd-temperature-high";
            title = "HDD temperature high";
            expr = ''smartctl_device_temperature{temperature_type="current", device=~"sd.*"}'';
            threshold = 55;
            for = "10m";
            summary = "{{ $labels.device }} on {{ $labels.host }} is at {{ $values.A.Value }}°C";
          })
          (mkRule {
            uid = "nvme-temperature-high";
            title = "NVMe temperature high";
            expr = ''smartctl_device_temperature{temperature_type="current", device=~"nvme.*"}'';
            threshold = 75;
            for = "10m";
            summary = "{{ $labels.device }} on {{ $labels.host }} is at {{ $values.A.Value }}°C";
          })
        ])

        (mkGroup "services" [
          (mkRule {
            uid = "scrape-target-down";
            title = "Scrape target down";
            expr = "up";
            op = "lt";
            threshold = 1;
            for = "5m";
            summary = "{{ $labels.job }} ({{ $labels.instance }}) on {{ $labels.host }} cannot be scraped";
          })
          (mkRule {
            uid = "monero-down";
            title = "Monero node down";
            expr = "monero_up";
            op = "lt";
            threshold = 1;
            for = "10m";
            summary = "monerod on {{ $labels.host }} is not answering RPC requests";
          })
          (mkRule {
            uid = "monero-not-synced";
            title = "Monero node not synced";
            expr = "monero_synchronized";
            op = "lt";
            threshold = 1;
            for = "1h";
            summary = "monerod on {{ $labels.host }} has been out of sync for over an hour";
          })
          (mkRule {
            uid = "qbittorrent-not-connectable";
            title = "qBittorrent not connectable";
            # "firewalled" means no peer got through the forwarded VPN port.
            expr = ''qbittorrent_transfer_connection_status{connection_status!="connected"}'';
            for = "1h";
            summary = "qBittorrent on {{ $labels.host }} has been {{ $labels.connection_status }} for over an hour";
          })
          (mkRule {
            uid = "qbittorrent-torrents-errored";
            title = "qBittorrent torrents errored";
            expr = ''sum by (host) (qbittorrent_torrent_states{name=~"error|missingFiles"})'';
            for = "15m";
            summary = "{{ $values.A.Value }} torrents on {{ $labels.host }} are errored or missing their files";
          })
        ])
      ];
    };
  };
}
