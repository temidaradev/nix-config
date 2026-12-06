{ lib, pkgs, ... }:

{
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = true;
  };

  services.displayManager.defaultSession = lib.mkForce "hyprland-uwsm";

  environment.systemPackages = with pkgs; [
    kitty
    hyprpaper
  ];

  systemd.user.services.quickshell-niri.wantedBy = [ "wayland-session@hyprland.desktop.target" ];
}
