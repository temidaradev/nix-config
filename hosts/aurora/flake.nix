{
  description = "This Mac's Aurora NixOS configuration";

  inputs.aurora.url = "github:aurora-silicon/nixos-aurora/channel-testing";
  inputs.kopuz = {
    url = "github:Kopuz-org/kopuz/495fa0e5b80bd552a65b985cb7606c2d5298b8bb";
    inputs.nixpkgs.follows = "aurora/nixpkgs";
  };

  outputs =
    { aurora, kopuz, ... }:
    let
      system = aurora.inputs.nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        specialArgs = { inherit kopuz aurora; };
        modules = [
          aurora.inputs.apple-silicon.nixosModules.default
          aurora.nixosModules.default
          aurora.nixosModules.image
          aurora.nixosModules.installed
          {
            nixpkgs.overlays = [
              aurora.inputs.apple-silicon.overlays.default
              aurora.overlays.default
            ];
            nix.registry.nixpkgs.flake = aurora.inputs.nixpkgs.lib.mkDefault aurora.inputs.nixpkgs;
          }
          ./machine.nix
        ];
      };
    in
    {
      packages.aarch64-linux.home = system.config.system.build.auroraHome;
      devShells.aarch64-linux.default = system.pkgs.mkShell {
        packages = import ./development.nix system.pkgs;
      };
      # The `aurora` output stays available even if you change networking.hostName.
      nixosConfigurations = {
        aurora = system;
      }
      // {
        ${system.config.networking.hostName} = system;
      };
    };
}
