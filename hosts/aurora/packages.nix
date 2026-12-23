{ pkgs, ... }:
{
  environment.systemPackages =
    (import ./development.nix pkgs)
    ++ (with pkgs; [
      wl-clipboard
      playerctl
      alsa-utils
      lm_sensors
      libimobiledevice
      ifuse
      unzip
      jq
      ripgrep
      fd
      git
      tmux
      lazygit
      btop
      # Use the cached CLI from the same pin without rebuilding EFL for the GPU overlay.
      (import pkgs.path { system = pkgs.stdenv.hostPlatform.system; }).fastfetch
      bat
      eza
      fzf
      zoxide
      starship
      tealdeer
      glow
    ]);
}
