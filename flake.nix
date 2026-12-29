# Ponto de entrada Flake do setup NixOS 26.05 + Home Manager (`arzon130`).
# Declara inputs (nixpkgs, unstable, home-manager, nix-cachyos-kernel) e expõe
# `nixosConfigurations.arzon130` (alias `nixos`) e `homeConfigurations.arzon130`.
{
  description = "NixOS and Home Manager configuration for arzon130";

  # === Flake Inputs ===
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
  };

  # === Flake Outputs ===
  outputs = { self, nixpkgs, nixpkgs-unstable, home-manager, ... }@inputs:
    let
      # Pull fast-moving desktop apps (vesktop & deadlock-mod-manager) from nixos-unstable.
      # pnpm-11.27.0 is temporarily permitted strictly for unstablePkgs as a build-time
      # dependency of deadlock-mod-manager-2.3.0 until upstream bumps pnpm.
      unstableAppsOverlay = final: prev:
        let
          unstablePkgs = import nixpkgs-unstable {
            system = prev.stdenv.hostPlatform.system;
            config = {
              allowUnfree = true;
              permittedInsecurePackages = [
                "pnpm-11.27.0"
              ];
            };
          };
        in
        {
          vesktop = unstablePkgs.vesktop;
          deadlock-mod-manager = unstablePkgs.deadlock-mod-manager;
        };
    in
    {
      # Full NixOS system configuration (rebuild via: sudo nixos-rebuild switch --flake ~/arzon130#arzon130)
      nixosConfigurations.arzon130 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };

        modules = [
          ./hosts/arzon130/configuration.nix
          home-manager.nixosModules.home-manager

          {
            nixpkgs.overlays = [ unstableAppsOverlay ];

            # Integrate Home Manager into the system rebuild using shared pkgs
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              backupFileExtension = "backup";
              users.arzon130 = import ./modules/home/home.nix;
            };
          }
        ];
      };

      # Alias matching networking.hostName = "nixos" so `nh os switch` works without -H arzon130
      nixosConfigurations.nixos = self.nixosConfigurations.arzon130;

      # Standalone Home Manager configuration for user-only updates
      homeConfigurations.arzon130 =
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config.allowUnfree = true;
            overlays = [ unstableAppsOverlay ];
          };

          modules = [
            ./modules/home/home.nix
          ];
        };
    };
}
