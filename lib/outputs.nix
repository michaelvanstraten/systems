{ nixpkgs-unstable, ... }@inputs:
{
  lib = {
    callOutputs = import ./callOutputs.nix inputs;
    forAllSystems =
      function:
      with nixpkgs-unstable;
      (lib.genAttrs [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-darwin"
        "x86_64-linux"
      ])
        (
          system:
          function (
            import nixpkgs-unstable {
              inherit system;
            }
          )
        );
  };
}
