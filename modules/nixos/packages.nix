{ pkgs, system, flakeInputs, ... }:

{
  # Packages shared by all NixOS hosts (desktop + laptop).
  # Host-specific additions live in hosts/<host>/packages.nix.
  environment.systemPackages = (with pkgs; [
    # Networking
    localsend
    proton-vpn
    google-chrome

    # Qt runtime for the shell and Qt apps
    kdePackages.qtmultimedia
    qt6Packages.qtbase
    qt6Packages.qttools
    qt6Packages.qtsvg
    qt6Packages.qtdeclarative
    qt6Packages.qtwayland
    qt6Packages.qtwebsockets

    # MTP (Android) & iPhone tools
    libmtp
    go-mtpfs
    libimobiledevice
    ifuse
    usbmuxd

    # Desktop
    bibata-cursors
    fuzzel
    swaylock
    swayidle
    xwayland-satellite
    feh
    xdg-desktop-portal-wlr
    whatsapp-electron
    gsmartcontrol
    smartmontools
    qbittorrent
    jellyfin-media-player
    parted
    alacritty
    librespot

    # Development tools
    cachix
    unzip
    (btop.override { cudaSupport = false; rocmSupport = false; })
    ddcutil
    brightnessctl
    lm_sensors
    android-studio
    docker-compose
    swappy
    cargo-tauri
    trunk
    libqalculate
    material-symbols
    slack
    dioxus-cli
    sqlite
    stripe-cli
    tigervnc
    chromium
    autossh

    # Editors
    vscode
    zed-editor
    lmstudio

    # Languages
    uv
    odin
    gcc
    binutils

    # Desktop tools
    wl-clipboard
    grim
    slurp
    wf-recorder
    gpu-screen-recorder
    nixos-icons
    papirus-icon-theme
    adwaita-icon-theme
    hicolor-icon-theme
    shared-mime-info
    qalculate-gtk
    kdePackages.gwenview
    pavucontrol
    playerctl
    pamixer
    alsa-utils

    # Applications
    thunderbird
    telegram-desktop
    ghostty
    kdePackages.dolphin
  ]) ++ [
    flakeInputs.helium.packages.${system}.default
    flakeInputs.kopuz.packages.${system}.default
    # Keep Plasma Discover alongside App Center and show both on Hyprland.
    (flakeInputs.appcenter.packages.${system}.default.overrideAttrs (old: {
      postInstall = (old.postInstall or "") + ''
        rm "$out/bin/"{discover,plasma-discover,flufflinux-discover}
        rm "$out/share/applications/"org.kde.discover*.desktop
        rm "$out/share/icons/hicolor/scalable/apps/"{plasmadiscover,flufflinuxplasmadiscover}.svg
        sed -i -e '/^OnlyShowIn=/d' -e 's/^NoDisplay=true$/NoDisplay=false/' \
          -e 's/^Exec=flufflinux-appcenter /Exec=flufflinux-appcenter --desktopfile flufflinux-appcenter /' \
          "$out/share/applications/flufflinux-appcenter.desktop"
      '';
    }))
    flakeInputs.autolith.packages.${system}.default
    flakeInputs.zen-browser.packages.${system}.default
  ];
}
