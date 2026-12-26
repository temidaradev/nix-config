{ lib, pkgs, ... }:
{
  aurora.update.flake = "/home/temidaradev/dotfiles#aurora";
  zramSwap.enable = true;

  # Run prebuilt generic-Linux binaries (e.g. ~/.local/bin/agy) via a stub /lib/ld-linux-aarch64.so.1.
  programs.nix-ld.enable = true;

  # Prevent /boot (974 MiB ext4) from hitting ENOSPC across custom kernel builds.
  boot.loader.grub.configurationLimit = 6;

  # Silence stage-1 initrd cloud IMDS generator failure (no hwdb.bin in initrd).
  boot.kernelParams = [ "systemd.imds=no" ];

  # Silence 16 KiB-page mTHP khugepaged max_ptes_none boot warning and disable
  # Apple Force Touch deep click (Force Click) at runtime.
  systemd.tmpfiles.rules = [
    "w /sys/kernel/mm/transparent_hugepage/khugepaged/max_ptes_none - - - - 0"
    "w /sys/module/hid_magicmouse/parameters/haptic_deep_threshold - - - - 0"
  ];

  # Allow clamshell mode: keep the system awake on lid close when an external display is connected.
  # Must live in /etc/systemd/logind.conf.d/99-* to override /run/systemd/logind.conf.d/90-aurora-m5-lid.conf.
  environment.etc."systemd/logind.conf.d/99-clamshell.conf".text = ''
    [Login]
    HandleLidSwitchDocked=ignore
  '';

  # Zram-optimal VM + battery NVMe/Btrfs writeback coalescing + hardening/BBR.
  boot.kernel.sysctl = {
    "debug.exception-trace" = 1;
    "vm.swappiness" = 180;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
    "vm.dirty_writeback_centisecs" = 1500;
    "kernel.dmesg_restrict" = 1;
    "kernel.unprivileged_bpf_disabled" = 1;
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
  };

  # Actually monitor slices under systemd-oomd instead of leaving it idle.
  systemd.oomd = {
    enable = true;
    enableRootSlice = true;
    enableSystemSlice = true;
    enableUserSlices = true;
  };

  # Unlock full local 5/6 GHz Wi-Fi channels & TX power limits; disable scan MAC
  # randomization to prevent BCM4388 cur_etheraddr -52 join wedges after S2R wake.
  hardware.wirelessRegulatoryDatabase = true;
  networking.networkmanager.wifi.scanRandMacAddress = false;
  boot.extraModprobeConfig = ''
    options cfg80211 ieee80211_regdom=TR
    options hid_magicmouse haptic_deep_threshold=0 haptic_deep_keycode=0
  '';

  # Periodic Btrfs checksum scrub & Nix store hygiene.
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.optimise.automatic = true;
  nix.settings = {
    max-jobs = lib.mkDefault 2;
    cores = lib.mkDefault 8;
  };

  fonts.fontconfig.defaultFonts.monospace = [
    "JetBrainsMono Nerd Font"
    "CaskaydiaCove Nerd Font"
  ];

  # Secure Enclave Touch-ID FIDO2/WebAuthn passkeys & hardware-backed SSH keys.
  aurora.fido = {
    enable = true;
    settings.touchid.policy = "touchid-any";
  };
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/69-sep-key-uaccess.rules" ''
      KERNEL=="sep-key", TAG+="uaccess"
    '')
  ];
  environment.sessionVariables.SSH_SK_PROVIDER = "/run/current-system/sw/lib/libaurora-sep-sk.so";

  imports = [
    ./hardware.nix
    ./packages.nix
    ./apps.nix
    ./kernel.nix
    ./battery.nix
    ./panel-calibration.nix
    ./modules/nixos/desktop
    ./modules/nixos/services
    ./modules/nixos/system
    ./modules/home
  ];
}
