{
  lib,
  makemkv,
  writers,
  # Inside the Tdarr cache, so that a node takes a staged file with a rename
  # on the share instead of a copy through it.
  stagingDir ? "/var/lib/tdarr/cache/iso-staging",
}:
writers.writePython3Bin "tdarr-iso-to-mkv" {
  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [ makemkv ])
    "--set-default"
    "TDARR_ISO_STAGING_DIR"
    stagingDir
  ];
} (builtins.readFile ./iso-to-mkv.py)
