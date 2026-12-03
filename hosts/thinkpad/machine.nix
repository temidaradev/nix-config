{ lib, pkgs, ... }:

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

  # Extra "eac" specialisation with the CachyOS-signed EAC kernel; installed as
  # its own CachyOS-signed boot entry by `sudo cachyos-eac-install`.
  cachyos-eac.enable = true;

  # The prebuilt EAC package set only carries the kernel; borrow userspace
  # tools built from kernel sources (cpupower, used by powerManagement) from
  # the normal kernel set. Priority 40 beats the module's mkForce (50).
  specialisation.eac.configuration.boot.kernelPackages = lib.mkOverride 40
    (pkgs.cachyosKernels.linuxPackages-cachyos-eac.extend (_final: _prev: {
      inherit (pkgs.linuxPackages_latest) cpupower;
    }));
  # Out-of-tree modules can't load under the EAC kernel (not CachyOS-signed).
  specialisation.eac.configuration.hardware.openrazer.enable = lib.mkForce false;

  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  environment.systemPackages = packages.system ++ shared ++ [
    # `sudo eac-reboot`: boot the CachyOS-signed systemd-boot once and have it
    # pick the cachyos-eac.conf entry, the only chain EAC accepts. The next
    # reboot after that returns to the normal boot.
    (pkgs.writeShellApplication {
      name = "eac-reboot";
      runtimeInputs = with pkgs; [ efibootmgr systemd gnused coreutils ];
      text = ''
        [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }
        num=$(efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\* CachyOS EAC.*/\1/p' | head -n1)
        [ -n "$num" ] || { echo 'no "CachyOS EAC" firmware entry; run cachyos-eac-install' >&2; exit 1; }
        efibootmgr --quiet --bootnext "$num"
        bootctl set-oneshot cachyos-eac.conf
        echo "Rebooting into CachyOS EAC (firmware entry $num)..."
        systemctl reboot
      '';
    })
  ];
}
