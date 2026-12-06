{ pkgs, ... }:

let
  packages = import ./packages.nix { inherit pkgs; };
  shared = import ../../modules/shared/packages.nix { inherit pkgs; };
in
{
  imports = [
    ./hardware.nix
    ./clanman.nix
    ../../modules/nixos
  ];

  networking.hostName = "thinkpad";
  system.stateVersion = "26.05";
  temidaradev.role = "laptop";

  # Required by Fortnite's EAC (see modules/nixos/gaming).
  boot.kernelParams = [ "intel_iommu=on" ];

  temidaradev.eac.xeKernelParams = [ "xe.force_probe=7d51" "i915.force_probe=!7d51" ];

  specialisation.xe.configuration = { config, ... }: {
    system.nixos.tags = [ "xe" ];
    boot.kernelParams = config.temidaradev.eac.xeKernelParams;
  };

  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  environment.systemPackages = packages.system ++ shared;

  systemd.tmpfiles.rules = [
    "w /sys/class/drm/card*/engine/rcs0/heartbeat_interval_ms - - - - 10000"
    "w /sys/class/drm/card*/engine/ccs0/heartbeat_interval_ms - - - - 10000"
    "w /sys/class/drm/card*/engine/rcs0/preempt_timeout_ms - - - - 60000"
    "w /sys/class/drm/card*/engine/ccs0/preempt_timeout_ms - - - - 60000"
  ];
}
