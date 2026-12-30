{
  config,
  ...
}:
let
  clientsPort = 51821;
in
{
  sops.secrets."newt/env" = { };

  services.newt = {
    enable = true;
    environmentFile = config.sops.secrets."newt/env".path;
    settings.port = clientsPort;
  };

  networking.firewall.allowedUDPPorts = [ clientsPort ];
}
