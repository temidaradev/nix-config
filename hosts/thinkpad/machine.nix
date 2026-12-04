{ pkgs, ... }:

let
  packages = import ./packages.nix { inherit pkgs; };
  shared = import ../../modules/shared/packages.nix { inherit pkgs; };
in
{
  imports = [
    ./hardware.nix
    ../../modules/nixos
  ];

  networking.hostName = "thinkpad";
  system.stateVersion = "26.05";
  temidaradev.role = "laptop";

  # Required by Fortnite's EAC (see modules/nixos/gaming).
  boot.kernelParams = [ "intel_iommu=on" ];

  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  environment.systemPackages = packages.system ++ shared;
}
