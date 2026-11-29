{ pkgs }:

# Desktop-only packages (shared NixOS packages live in modules/nixos/packages.nix).
with pkgs; {
  system = [
    # Gaming
    lunar-client
    heroic
    wine

    # Networking & apps
    nicotine-plus
    doublecmd
    rar
    discordo
    youtube-tui
    kdePackages.konsole
    tradingview
    antigravity-ide
    ollama
    pear-desktop
    blender
    godot
    calibre
    ani-cli

    # Hardware & development tools
    qmk
    qmk-udev-rules
    arduino-ide
    solaar
    xdotool

    # Extra icon / GTK themes
    pantheon.elementary-icon-theme
    tango-icon-theme
    arc-icon-theme
    gnome-themes-extra
  ];
}
