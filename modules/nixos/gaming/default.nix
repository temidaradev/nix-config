{ pkgs, ... }:

{
  imports = [
    ./eac.nix
    ./steam
  ];

  programs.gamemode = {
    enable = true;
    enableRenice = true;
    settings = {
      general = {
        renice = 10;
        softrealtime = "auto";
        ioprio = 0;
      };
      gpu = {
        apply_gpu_optimisations = "accept-responsibility";
        gpu_device = 0;
      };
      cpu = {
        park_cores = "no";
        pin_cores = "no";
      };
    };
  };

  environment.systemPackages = with pkgs; [
    gamemode
    gamescope
    epic-games-launcher
  ];

  # Epic's EAC installer (run via pkexec) writes its systemd units to
  # /usr/lib/systemd/system and its service binary to /usr/local/bin, which
  # don't exist on NixOS. systemd already searches /usr/lib/systemd/system, so
  # creating the dirs is enough; the binary runs through nix-ld (enabled in
  # modules/nixos/system/nix).
  # EAC refuses to launch Fortnite unless kexec_load is disabled from boot.
  # This blocks kexec until the next reboot.
  # It also requires translated (non-passthrough) IOMMU DMA. Intel hosts add
  # intel_iommu=on in their host config; AMD enables its IOMMU by default.
  boot.kernelParams = [
    "sysctl.kernel.kexec_load_disabled=1"
    "iommu.passthrough=0"
  ];

  systemd.tmpfiles.rules = [
    "d /usr/lib/systemd/system 0755 root root -"
    "d /usr/lib/systemd/system/sockets.target.d 0755 root root -"
    "d /usr/local/bin 0755 root root -"
  ];
}
