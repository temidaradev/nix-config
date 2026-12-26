{ config, lib, pkgs, ... }:
let
  aquamarinePatched = pkgs.aquamarine.overrideAttrs (old: {
    patchFlags = [ "-p1" "--fuzz=0" ];
    patches = (old.patches or [ ]) ++ [
      ../../../patches/omarchy-power/aq-yuv-scaled-scanout.patch
      ../../../patches/omarchy-power/aq-overlay-underlay-plane.patch
      ../../../patches/omarchy-power/aq-scanout-modifier-validation.patch
    ];
  });
  # Apple Silicon firmware-27 external DCP primary planes expose alpha-only
  # formats (ARGB8888/ABGR8888/ARGB2101010) rather than XRGB8888. Fall back to
  # ARGB/ABGR when XRGB/XBGR is not offered by the output's primary plane, plus
  # omarchy power-efficiency patches (VRR idle/video cadence, YUV/underlay video,
  # Direct-to-outFB, 0 Hz idle timers, TBDR damage snap, rounded interior fast path).
  hyprlandPatched = (pkgs.hyprland.override {
    aquamarine = aquamarinePatched;
  }).overrideAttrs (old: {
    patchFlags = [ "-p1" "--fuzz=0" ];
    patches = (old.patches or [ ]) ++ [
      ../../../patches/hyprland-alpha-primary-formats.patch
      ../../../patches/omarchy-power/hypr-xwayland-fs-hidpi-opaque.patch
      ../../../patches/omarchy-power/hypr-vrr-yuv-outfb-underlay-power.patch
      ../../../patches/omarchy-power/hypr-23.9-23.10-power-wave.patch
    ];
  });
  hyprKineticScroll = pkgs.callPackage ../../../pkgs/hypr-kinetic-scroll {
    hyprland = hyprlandPatched;
  };
  sidebarPython = pkgs.python3.withPackages (ps: [ ps.icalendar ps.python-dateutil ]);
  auroraFans = pkgs.writeScriptBin "aurora-fans" (
    "#!${pkgs.python3}/bin/python3 -I\n" +
    lib.removePrefix "#!/run/current-system/sw/bin/python3 -I\n"
      (builtins.readFile ../../../pkgs/aurora-fans.py)
  );
  auroraTrackpad = pkgs.writeScriptBin "aurora-trackpad" (
    "#!${pkgs.python3}/bin/python3 -I\n" +
    lib.removePrefix "#!/run/current-system/sw/bin/python3 -I\n"
      (builtins.readFile ../../../pkgs/aurora-trackpad.py)
  );
  basiliskThumb = pkgs.writeScriptBin "basilisk-thumb" (
    "#!${pkgs.python3}/bin/python3 -I\n" +
    lib.removePrefix "#!/usr/bin/env python3\n"
      (builtins.readFile ../../../pkgs/basilisk-thumb.py)
  );
  sidebarBackend = pkgs.writeShellApplication {
    name = "shell-sidebar-backend";
    runtimeInputs = with pkgs; [ pipewire wireplumber pulseaudio procps iputils networkmanager hyprland wl-clipboard cliphist libnotify systemd polkit wlsunset wf-recorder ];
    text = ''
      exec ${sidebarPython}/bin/python3 ${../../home/dotfiles/quickshell/scripts/sidebar.py} "$@"
    '';
  };
  clipboardStore = pkgs.writeShellApplication {
    name = "shell-clipboard-store";
    runtimeInputs = [ pkgs.cliphist pkgs.coreutils ];
    text = ''
      if [[ ! -e "''${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/clipboard-paused" ]]; then
        exec cliphist store
      fi
      exec cat >/dev/null
    '';
  };
  # Spawned from config.kdl; wrappers keep store paths out of it.
  polkitAgent = pkgs.writeShellScriptBin "niri-polkit-agent" ''
    exec ${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1
  '';
  gtkSettings = pkgs.writeShellScriptBin "niri-gtk-settings" ''
    g=${pkgs.glib}/bin/gsettings
    $g set org.gnome.desktop.interface gtk-theme 'Breeze-Dark'
    $g set org.gnome.desktop.interface color-scheme 'prefer-dark'
    $g set org.gnome.desktop.interface icon-theme 'breeze-dark'
    $g set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic'
    $g set org.gnome.desktop.interface cursor-size 32
    $g set org.gnome.desktop.interface font-name 'JetBrainsMono Nerd Font 10'
    $g set org.gnome.desktop.interface monospace-font-name 'JetBrainsMono Nerd Font 10'
    $g set org.gnome.desktop.interface text-scaling-factor 1.0
  '';
  syncDisplayScale = pkgs.writeShellScriptBin "sync-display-scale" ''
    g=${pkgs.glib}/bin/gsettings
    mons=$(${hyprlandPatched}/bin/hyprctl monitors -j 2>/dev/null || echo '[]')
    has_edp=$(echo "$mons" | ${pkgs.jq}/bin/jq -r '[.[] | select(.name == "eDP-1" and (.disabled // false | not))] | length')
    has_hdmi=$(echo "$mons" | ${pkgs.jq}/bin/jq -r '[.[] | select(.name == "HDMI-A-1" and (.disabled // false | not))] | length')
    cur_qt=$(systemctl --user show-environment | sed -n 's/^QT_SCREEN_SCALE_FACTORS=//p')
    if [ "$has_edp" -eq 0 ] && [ "$has_hdmi" -gt 0 ]; then
      $g set org.gnome.desktop.interface text-scaling-factor 0.85
      want_qt="HDMI-A-1=0.85"
    else
      $g set org.gnome.desktop.interface text-scaling-factor 1.0
      if [ "$has_hdmi" -gt 0 ]; then
        want_qt="HDMI-A-1=0.85"
      else
        want_qt=""
      fi
    fi
    if [ "$cur_qt" != "$want_qt" ]; then
      if [ -n "$want_qt" ]; then
        systemctl --user set-environment "QT_SCREEN_SCALE_FACTORS=$want_qt"
      else
        systemctl --user unset-environment QT_SCREEN_SCALE_FACTORS
      fi
      systemctl --user restart quickshell-niri 2>/dev/null || true
    fi
  '';
  # Mod+Shift+S: pick an area, save and copy it. The shell shows a thumbnail
  # to annotate (swappy) or drag from.
  screenshot = pkgs.writeShellScriptBin "niri-screenshot" ''
    set -e
    mkdir -p "$HOME/Pictures/Screenshots"
    area=$(${pkgs.slurp}/bin/slurp) || exit 0
    f="$HOME/Pictures/Screenshots/$(date '+%Y-%m-%d %H-%M-%S').png"
    ${pkgs.grim}/bin/grim -g "$area" "$f"
    ${pkgs.wl-clipboard}/bin/wl-copy < "$f"
    ${pkgs.quickshell}/bin/qs ipc call shot thumb "$f"
  '';

  # PATH for the shell service: NixOS gives user services a minimal PATH, and
  # everything launched from the app drawer inherits it.
  sessionPath = [
    "/run/wrappers"
    "/run/current-system/sw"
    "/etc/profiles/per-user/%u"
    "%h/.nix-profile"
    "%h/.local/state/nix/profile"
    "/nix/var/nix/profiles/default"
    "%h/.local/share/flatpak/exports"
    "/var/lib/flatpak/exports"
  ];
in
{
  programs.hyprland = {
    enable = true;
    package = hyprlandPatched;
    xwayland.enable = true;
    withUWSM = true;
  };

  environment.etc."hypr/plugins/libhypr-kinetic-scroll.so".source =
    "${hyprKineticScroll}/lib/libhypr-kinetic-scroll.so";

  services.displayManager.defaultSession = lib.mkForce "hyprland-uwsm";
  services.displayManager.plasma-login-manager.settings = {
    Greeter.PreselectedSession = "hyprland-uwsm.desktop";
    Users.ReuseSession = false;
  };

  programs.dconf.enable = true;
  services.libinput.enable = true;
  services.gnome.gnome-keyring.enable = true;
  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.policykit.exec" &&
          subject.user == "temidaradev" &&
          subject.active && subject.local) {
        var prog = String(action.lookup("program") || "");
        if (prog == "/run/current-system/sw/bin/aurora-fans" ||
            prog == "${auroraFans}/bin/aurora-fans" ||
            prog == "/run/current-system/sw/bin/aurora-trackpad" ||
            prog == "${auroraTrackpad}/bin/aurora-trackpad") {
          return polkit.Result.YES;
        }
      }
    });
  '';
  security.pam.services.swaylock.fprintAuth = true;

  # Unprivileged hidraw access for mouse-battery (LXDDZ / Razer mice).
  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="1d57", TAG+="uaccess"
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="1532", TAG+="uaccess"
  '';

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    SDL_VIDEODRIVER = "wayland";
    VK_DRIVER_FILES = "/run/opengl-driver/share/vulkan/icd.d/aurora_icd.aarch64.json:/run/opengl-driver/share/vulkan/icd.d/lvp_icd.aarch64.json";
  };

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-hyprland
    ];
    config = {
      common.default = [ "gtk" ];
      KDE.default = [ "kde" "gtk" ];
      Hyprland.default = [ "hyprland" "gtk" ];
    };
  };

  systemd.user.services.quickshell-niri = {
    description = "Quickshell (Hyprland shell)";
    partOf = [ "graphical-session.target" ];
    after = [ "aurora-dotfiles.service" "graphical-session.target" ];
    wants = [ "aurora-dotfiles.service" ];
    requisite = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    path = sessionPath;
    environment = {
      QT_QPA_PLATFORM = "wayland";
      QT_QPA_PLATFORMTHEME = "kde";
      MALLOC_TRIM_THRESHOLD_ = "65536";
    };
    serviceConfig = {
      Type = "exec";
      ExecStart = "${pkgs.quickshell}/bin/qs";
      Restart = "on-failure";
      RestartSec = "2s";
      TimeoutStopSec = "5s";
      Slice = "session.slice";
    };
  };

  systemd.settings.Manager.DefaultTimeoutStopSec = "10s";

  environment.systemPackages = with pkgs; [
    hyprpaper
    quickshell
    fuzzel
    swaylock
    swayidle
    networkmanagerapplet
    pavucontrol
    nixos-icons
    playerctl
    cava
    libqalculate
    imagemagick
    libnotify
    curl
    pciutils
    grim
    slurp
    swappy
    wl-clipboard
    cliphist
    wlsunset
    wf-recorder
    brightnessctl
    nh
    bibata-cursors
    kdePackages.dolphin
    kdePackages.qtmultimedia
    qt6Packages.qtbase
    qt6Packages.qttools
    qt6Packages.qtsvg
    qt6Packages.qtdeclarative
    qt6Packages.qtwayland
    qt6Packages.qtwebsockets
    sidebarBackend
    clipboardStore
    polkitAgent
    gtkSettings
    syncDisplayScale
    screenshot
    auroraFans
    auroraTrackpad
    basiliskThumb
    (callPackage ../../../pkgs/cmf-buds { })
    (callPackage ../../../pkgs/sony-xm5 { })
    (callPackage ../../../pkgs/mouse-battery { })
    (callPackage ../../../pkgs/airpods { })
  ];
}
