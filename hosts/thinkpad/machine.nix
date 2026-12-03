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

  # Keep the CachyOS-signed EAC boot entry in sync on every rebuild (once it has
  # been installed with `sudo cachyos-eac-install`). The upstream installer
  # leaves `init=` out of the entry, so NixOS' initrd can't find the system
  # ("Failed to start Find NixOS closure"); add it here.
  boot.loader.systemd-boot.extraInstallCommands = ''
    eac_spec=/nix/var/nix/profiles/system/specialisation/eac
    eac_entry=/efi/loader/entries/cachyos-eac.conf
    if [ -d "$eac_spec" ] && [ -d /efi/EFI/cachyos-eac ]; then
      ${pkgs.cachyosKernels.cachyos-eac-install}/bin/cachyos-eac-install \
        --specialisation "$eac_spec" --esp /efi --no-firmware-entry >/dev/null 2>&1 \
        && ${pkgs.gnused}/bin/sed -i \
          "s|^options |options init=$(${pkgs.coreutils}/bin/readlink -f "$eac_spec")/init |" "$eac_entry" \
        && echo "cachyos-eac: boot entry updated" \
        || echo "cachyos-eac: WARNING, updating the EAC boot entry failed" >&2
    fi
  '';

  environment.systemPackages = packages.system ++ shared;
}
