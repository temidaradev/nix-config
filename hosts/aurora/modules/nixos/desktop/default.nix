{ pkgs, ... }:
{
  imports = [ ./hyprland.nix ];
  # Aurora's kde profile supplies Plasma, Wayland and the graphics stack.
  fonts.packages = with pkgs; [
    nerd-fonts.caskaydia-cove
    nerd-fonts.jetbrains-mono
    inter      # shell UI text
  ];
  environment.systemPackages = [ pkgs.kitty ];
}
