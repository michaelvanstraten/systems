{ config, lib, ... }:
let
  inherit (lib) head splitString;
  containerIp = name: head (splitString "/" config.containers.${name}.localAddress);
  proxyIp = containerIp "proxy-sidecar";
  servarrIp = containerIp "servarr";
  jellyfinIp = containerIp "jellyfin";
  jellyfinPort = config.services.newt.blueprint.private-resources.jellyfin.destination-port;
  sabnzbdIp = containerIp "sabnzbd";
  sabnzbdPort = config.services.newt.blueprint.private-resources.sabnzbd.destination-port;
  residentialProxyPort = 1080;

  tdarrNodes = lib.mapAttrsToList (_: node: node.address) (import ./services/tdarr/nodes.nix);
  tdarrNodeForwards = [
    {
      destination = containerIp "samba";
      port = 445;
    }
    {
      destination = containerIp "tdarr";
      port = config.containers.tdarr.config.services.tdarr.server.serverPort;
    }
  ];
  tdarrNodeRules = f: lib.concatMapStringsSep "\n  " f tdarrNodeForwards;
  vpnInterface = config.networking.airvpn.interface;
  vpnClients = config.networking.airvpn.clients;
  bridgePort = name: "vb-${name}";

  # Renders one nftables rule per VPN client, indented to sit inside a chain.
  vpnClientRules = f: lib.concatMapStringsSep "\n  " f (lib.attrNames vpnClients);

  vpnClientEgressChain = name: client: ''
    chain ${name}-egress {
      ${lib.concatStringsSep "\n  " (
        [ ''oifname "${vpnInterface}" accept'' ] ++ client.extraEgressRules ++ [ "drop" ]
      )}
    }
  '';

  vpnClientAntispoofTable =
    name: _:
    let
      port = bridgePort name;
      ip = containerIp name;
    in
    lib.nameValuePair "${name}-antispoof" {
      family = "bridge";
      content = ''
        chain prerouting {
          type filter hook prerouting priority filter; policy accept;

          iifname "${port}" ip saddr ${ip} accept
          iifname "${port}" arp saddr ip ${ip} accept

          iifname "${port}" drop
        }
      '';
    };
in
{
  assertions = lib.concatMap (
    name:
    let
      port = bridgePort name;
    in
    [
      {
        assertion = config.containers.${name}.hostBridge == "br-containers";
        message = ''
          The ${name} anti-spoof filter hooks the bridge family on ${port} and
          silently stops applying unless the container is attached to br-containers.
        '';
      }
      {
        assertion = builtins.stringLength port <= 15;
        message = ''
          systemd-nspawn shortens host-side veth names longer than 15 characters, which
          would leave ${port} unmatched by the ${name} anti-spoof filter.
        '';
      }
    ]
  ) (lib.attrNames vpnClients);

  networking.airvpn.clients.servarr.extraEgressRules = [
    # Residential SOCKS5 proxy on the sidecar.
    "ip daddr ${proxyIp} tcp dport ${toString residentialProxyPort} accept"
    # Library refresh notifications to Jellyfin.
    "ip daddr ${jellyfinIp} tcp dport ${toString jellyfinPort} accept"
    # Download client API on SABnzbd.
    "ip daddr ${sabnzbdIp} tcp dport ${toString sabnzbdPort} accept"
  ];

  networking.airvpn.clients.sabnzbd.extraEgressRules = [
    "ip daddr ${servarrIp} ct direction reply accept"
  ];

  networking.useDHCP = false;

  boot.kernelModules = [ "br_netfilter" ];

  boot.kernel.sysctl = {
    "net.bridge.bridge-nf-call-iptables" = 1;
    "net.bridge.bridge-nf-call-ip6tables" = 1;
  };

  systemd.network = {
    enable = true;

    netdevs = {
      "20-br-containers" = {
        netdevConfig = {
          Kind = "bridge";
          Name = "br-containers";
        };
      };

      "30-br-vms" = {
        netdevConfig = {
          Kind = "bridge";
          Name = "br-vms";
        };
      };
    };

    networks = {
      "10-enp6s0" = {
        matchConfig.Name = "enp6s0";
        networkConfig.DHCP = "yes";
      };

      "20-br-containers" = {
        matchConfig.Name = "br-containers";
        address = [ "10.100.0.1/24" ];
        bridgeConfig = { };
        linkConfig.RequiredForOnline = false;
        networkConfig = {
          ConfigureWithoutCarrier = true;
          IgnoreCarrierLoss = true;
        };
      };

      "30-br-vms" = {
        matchConfig.Name = "br-vms";
        address = [ "10.101.0.1/24" ];
        bridgeConfig = { };
        linkConfig.RequiredForOnline = false;
        networkConfig = {
          ConfigureWithoutCarrier = true;
          IgnoreCarrierLoss = true;
        };
      };
    };
  };

  networking.nat = {
    enable = true;
    internalInterfaces = [
      "br-containers"
      "br-vms"
    ];
    externalInterface = "enp6s0";
  };

  networking.nftables = {
    enable = true;
    tables = lib.mapAttrs' vpnClientAntispoofTable vpnClients // {
      "tdarr-nodes-nat" = {
        family = "ip";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat; policy accept;

            ${tdarrNodeRules (
              { destination, port }:
              ''iifname "enp6s0" ip saddr { ${lib.concatStringsSep ", " tdarrNodes} } tcp dport ${toString port} dnat to ${destination}''
            )}
          }
        '';
      };

      "filter" = {
        family = "inet";
        content = ''
          ${lib.concatStringsSep "\n" (lib.mapAttrsToList vpnClientEgressChain vpnClients)}
          chain forward {
            type filter hook forward priority 0; policy drop;

            # ---- VPN client isolation ----
            ${vpnClientRules (
              name: ''iifname "br-containers" ip saddr ${containerIp name} jump ${name}-egress''
            )}
            iifname "br-containers" meta nfproto ipv6 drop

            ct state established,related accept

            ${vpnClientRules (
              name:
              ''iifname "${vpnInterface}" oifname "br-containers" ip daddr ${containerIp name} ct status dnat accept''
            )}

            # ---- Ingress: Tdarr nodes -> containers ----

            ${tdarrNodeRules (
              { destination, port }:
              ''iifname "enp6s0" oifname "br-containers" ip daddr ${destination} tcp dport ${toString port} ct status dnat accept''
            )}

            # ---- Egress: bridges -> WAN ----

            iifname "br-containers" oifname "enp6s0" accept
            iifname "br-vms" oifname "enp6s0" accept
            iifname "tailscale0" oifname "enp6s0" accept

            # ---- Default deny: bridge-local & cross-bridge ----

            iifname "br-containers" oifname "br-containers" drop
            iifname "br-vms" oifname "br-vms" drop
            iifname "br-containers" oifname "br-vms" drop
            iifname "br-vms" oifname "br-containers" drop
          }
        '';
      };
    };
  };
}
