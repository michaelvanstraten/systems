{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.rustfs;
  inherit (lib) mkOption types;
  port = lib.last (lib.splitString ":" (cfg.settings.RUSTFS_ADDRESS or "0.0.0.0:9000"));

  policy =
    name: user:
    pkgs.writeText "rustfs-${name}.json" (
      builtins.toJSON {
        Version = "2012-10-17";
        Statement = lib.concatLists (
          lib.mapAttrsToList (bucket: access: [
            {
              Effect = "Allow";
              Action = [
                "s3:GetBucketLocation"
                "s3:ListBucket"
              ];
              Resource = [ "arn:aws:s3:::${bucket}" ];
            }
            {
              Effect = "Allow";
              Action = [
                "s3:GetObject"
              ]
              ++ lib.optionals (access == "readWrite") [
                "s3:PutObject"
                "s3:DeleteObject"
              ];
              Resource = [ "arn:aws:s3:::${bucket}/*" ];
            }
          ]) user.buckets
        );
      }
    );
in
{
  options.services.rustfs = {
    buckets = mkOption {
      type = types.attrsOf (
        types.submodule {
          options.versioning = lib.mkEnableOption "object versioning on this bucket";
        }
      );
      default = { };
      description = "Buckets to create. Removing a declaration never deletes stored objects.";
    };

    users = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            secretKeyFile = mkOption {
              type = types.path;
              description = "File containing the secret key. The user name is the access key.";
            };
            buckets = mkOption {
              type = types.attrsOf (
                types.enum [
                  "readOnly"
                  "readWrite"
                ]
              );
              description = "Bucket permissions granted by this user's managed policy.";
            };
          };
        }
      );
      default = { };
      description = "RustFS users to provision. Retired users must be revoked explicitly.";
    };
  };

  config = lib.mkIf (cfg.enable && (cfg.buckets != { } || cfg.users != { })) {
    assertions =
      lib.mapAttrsToList (name: _: {
        assertion = builtins.match "[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]" name != null;
        message = "Invalid RustFS bucket name: ${name}";
      }) cfg.buckets
      ++ lib.mapAttrsToList (name: user: {
        assertion =
          builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]{2,}" name != null
          && user.buckets != { }
          && lib.all (bucket: builtins.hasAttr bucket cfg.buckets) (lib.attrNames user.buckets);
        message = "RustFS user ${name} needs a valid access key and grants on declared buckets.";
      }) cfg.users;

    systemd.services.rustfs-provision = {
      description = "Provision RustFS buckets and access policies";
      wantedBy = [ "rustfs.service" ];
      after = [ "rustfs.service" ];
      partOf = [ "rustfs.service" ];
      requires = [ "rustfs.service" ];
      path = [
        pkgs.rustfs-cli
        pkgs.jq
        pkgs.openssl
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        DynamicUser = true;
        EnvironmentFile = cfg.environmentFile;
        LoadCredential = lib.mapAttrsToList (name: user: "${name}:${user.secretKeyFile}") cfg.users;
        RuntimeDirectory = "rustfs-provision";
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = "10s";
      };
      script = ''
        set -eu
        export HOME="$RUNTIME_DIRECTORY"
        credentials=$(jq -nr '(env.RUSTFS_ACCESS_KEY | @uri) + ":" + (env.RUSTFS_SECRET_KEY | @uri)')
        export RC_HOST_store="http://$credentials@127.0.0.1:"${lib.escapeShellArg port}
        ${lib.concatMapAttrsStringSep "\n" (name: bucket: ''
          rc bucket create --ignore-existing ${lib.escapeShellArg "store/${name}"}
          ${lib.optionalString bucket.versioning "rc bucket version enable ${lib.escapeShellArg "store/${name}"}"}
        '') cfg.buckets}
        ${lib.concatMapAttrsStringSep "\n" (name: user: ''
          rc admin user info store ${name} >/dev/null || {
            [ "$?" = 5 ] || exit 1
            # Only the add command requires a password on the command line.
            rc admin user add store ${name} "$(openssl rand -hex 20)"
          }
          rc admin user passwd store ${name} --password-file "$CREDENTIALS_DIRECTORY/${name}"
          rc admin policy create store nix-${name} ${policy name user}
          rc admin policy attach store nix-${name} --user ${name}
        '') cfg.users}
      '';
    };
  };
}
