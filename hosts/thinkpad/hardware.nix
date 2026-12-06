# ThinkPad E16 Gen 3 (21SR006UTX): Core Ultra 7 255H, Arc 140T iGPU, 32GB DDR5,
# 1TB NVMe (M.2 2242), Intel AX211 Wi-Fi 6E, 16" 1920x1200 60Hz.

{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "thunderbolt" "nvme" "usb_storage" "sd_mod" "sdhci_pci" ];
  boot.initrd.kernelModules = [ ];
  boot.extraModulePackages = [ ];

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/671df35e-f8a7-47bb-a811-7e7103533e52";
    fsType = "ext4";
  };
  # The 200M ESP is shared with Windows and too small for NixOS kernels, so
  # systemd-boot stays on the ESP (/efi) and kernels/initrds live on a 1G
  # XBOOTLDR partition (/boot).
  fileSystems."/efi" = {
    device = "/dev/disk/by-uuid/1EF7-EA14";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };
  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/27A7-A632";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };
  boot.loader.efi.efiSysMountPoint = "/efi";
  boot.loader.systemd-boot.xbootldrMountPoint = "/boot";
  boot.loader.systemd-boot.consoleMode = "max";
  swapDevices = [ ];

  networking.useDHCP = lib.mkDefault true;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
