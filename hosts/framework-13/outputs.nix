{
  self,
  nixos-unstable,
  home-manager,
  nixos-hardware,
  ...
}:
{
  nixosConfigurations.framework-13 = nixos-unstable.lib.nixosSystem {
    modules = [
      (self.lib.mkModule ./configuration.nix { })
      ./hardware-configuration.nix
      ./gaming.nix
      nixos-hardware.nixosModules.framework-amd-ai-300-series
      self.nixosModules.all
      self.sharedModules.all
      home-manager.nixosModules.home-manager
      {
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          users.michael = self.lib.mkModule ./home.nix { };
          backupFileExtension = "bak";
        };
      }
    ];
  };
}
