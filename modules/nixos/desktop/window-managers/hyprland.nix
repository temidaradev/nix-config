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

  systemd.user.services.quickshell-niri.wantedBy = [ "graphical-session.target" ];

  systemd.settings.Manager.DefaultTimeoutStopSec = "10s";
}
