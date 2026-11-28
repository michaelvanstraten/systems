{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.newt;
  blueprintPath = "newt/blueprint.yml";
in
{
  config = lib.mkIf cfg.enable {
    environment.etc.${blueprintPath} = {
      source = (pkgs.formats.yaml { }).generate "blueprint.yml" cfg.blueprint;
      mode = "0444";
    };

    systemd.services.newt = {
      restartIfChanged = false;

      serviceConfig.ExecStart = lib.mkForce "${lib.getExe cfg.package} ${
        lib.cli.toCommandLineShellGNU { } (cfg.settings // { blueprint-file = "/etc/${blueprintPath}"; })
      }";
    };
  };
}
