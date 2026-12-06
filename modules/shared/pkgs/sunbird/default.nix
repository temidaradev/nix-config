{
  lib,
  stdenvNoCC,
  fetchurl,
  appimageTools,
  makeDesktopItem,
  writeShellScript,
  # Linux runtime tools
  coreutils,
  curl,
  gawk,
  gnugrep,
  gnused,
  gzip,
  libnotify,
  # Darwin build tools
  unzip,
  librsvg,
  libicns,
}:

let
  version = "gd033504";
  isDarwin = stdenvNoCC.hostPlatform.isDarwin;

  sources = {
    x86_64-linux = {
      url = "https://dl.redeem.saarland/desktop/${version}/discord-phoenix-linux-x64.AppImage";
      hash = "sha256-NAqMDCyykU265/LyRIrlhRvFadrGG+6Znak1jhG/dyQ=";
      loader = "libphoenix-linux-x86_64.so";
    };
    aarch64-darwin = {
      url = "https://dl.redeem.saarland/desktop/${version}/macos-arm64.zip";
      hash = "sha256-BjbTnSh0aUHnqPkukxiINw2B5IpCbwLLFV/ivLp5/+4=";
    };
  };

  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "sunbird: unsupported platform ${stdenvNoCC.hostPlatform.system}");

  src = fetchurl {
    inherit (source) url hash;
  };

  # ---------------------------------------------------------------------------
  # Linux (NixOS): wrapped Discord Phoenix AppImage + Sunbird preloader launcher
  # ---------------------------------------------------------------------------
  discordPhoenixLinux = appimageTools.wrapType2 {
    pname = "discord-phoenix";
    inherit version src;
    extraPkgs =
      pkgs: with pkgs; [
        alsa-lib
        curl
        fontconfig
        gst_all_1.gstreamer
        libdrm
        libpulseaudio
        libsecret
        libva
        libxkbcommon
        mesa
        pipewire
        vulkan-loader
        wayland
        libxcb
      ];
  };

  linuxLauncher = writeShellScript "sunbird" ''
    set -eu

    export PATH="${
      lib.makeBinPath [
        coreutils
        curl
        gawk
        gnugrep
        gnused
        gzip
        libnotify
      ]
    }:$PATH"

    site="''${SUNBIRD_SITE:-https://assets.sunbird.tools}"
    data="''${XDG_DATA_HOME:-$HOME/.local/share}"
    home="$data/sunbird"
    discord="${discordPhoenixLinux}/bin/discord-phoenix"
    loader="${source.loader}"

    case "$site" in
      https://*) proto='=https' ;;
      http://127.0.0.1 | http://127.0.0.1[:/]* | http://localhost | http://localhost[:/]*) proto='=http' ;;
      *)
        echo "SUNBIRD_SITE must be https:// or a localhost server, not $site" >&2
        exit 1
        ;;
    esac

    case "$home" in
      *[[:space:]:\"\$\`\\\']*)
        echo "Sunbird can't store its loader under $home: set XDG_DATA_HOME to a path without spaces, colons or quotes." >&2
        exit 1
        ;;
    esac

    mkdir -p "$home"

    fetch() { curl -fsSL --proto "$proto" --proto-redir =https "$@" 2>/dev/null; }
    # CRC-32 as version.json lists it: gzip's trailer holds it, little-endian.
    crc32() { gzip -c <"$1" | tail -c8 | od -An -N4 -tu4 | tr -d ' \n'; }

    conf="''${LIBDISCORD_DATA_DIR:-''${XDG_DATA_HOME:-$HOME/.local/share}/discord-phoenix}/sunbird/launcher.conf"
    manifest=""
    version=""
    if [ "''${1:-}" = --update ] || [ ! -f "$home/libphoenix.so" ] ||
       ! grep -qx 'auto_update=false' "$conf" 2>/dev/null; then
      manifest=$(fetch --max-time 5 "$site/version.json" || true)
      version=$(printf '%s\n' "$manifest" | sed -n 's/.*"loader": *"\([^"]*\)".*/\1/p')
    fi

    if [ -n "$version" ] && [ "$version" != "$(cat "$home/version" 2>/dev/null || true)" ]; then
      want=$(printf '%s\n' "$manifest" | sed -n "s/.*\"$loader\": *\([0-9]*\).*/\1/p")
      tmp=$(mktemp "$home/libphoenix.so.XXXXXX")
      if fetch --max-time 60 -o "$tmp" "$site/plugins/$loader" &&
         [ -n "$want" ] && [ "$(crc32 "$tmp")" = "$want" ]; then
        mv "$tmp" "$home/libphoenix.so"
        echo "$version" >"$home/version"
      else
        rm -f "$tmp"
      fi
    fi

    [ "''${1:-}" = --update ] && exit 0

    if [ ! -f "$home/libphoenix.so" ]; then
      msg="Sunbird hasn't been downloaded yet. Check your connection and open Sunbird again."
      command -v notify-send >/dev/null 2>&1 && notify-send -a Sunbird Sunbird "$msg" || true
      echo "$msg" >&2
      exit 1
    fi

    while [ "''${1:-}" = --no-runtime ] || [ "''${1:-}" = --gate-only ]; do
      export SUNBIRD_GATE_ONLY=1
      shift
    done

    # A second Discord hands off to the running one and exits, so one running
    # without Sunbird is restarted with it.
    pids=""
    sunbird=""
    for p in /proc/[0-9]*; do
      [ -r "$p/comm" ] || continue
      comm=$(cat "$p/comm" 2>/dev/null || true)
      case "$comm" in
        discord-phoenix | DiscordDevelopm*)
          pids="$pids ''${p#/proc/}"
          grep -q libphoenix "$p/maps" 2>/dev/null && sunbird=1
          ;;
      esac
    done
    if [ -n "$pids" ] && [ -z "$sunbird" ]; then
      kill $pids 2>/dev/null || true
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        alive=""
        for pid in $pids; do kill -0 "$pid" 2>/dev/null && alive=1; done
        [ -z "$alive" ] && break
        sleep 0.5
      done
    fi

    export LD_PRELOAD="$home/libphoenix.so''${LD_PRELOAD:+:$LD_PRELOAD}"
    exec "$discord" "$@"
  '';

  linuxDesktopItem = makeDesktopItem {
    name = "sunbird";
    desktopName = "Sunbird";
    comment = "Discord Phoenix with Sunbird";
    exec = "sunbird %U";
    icon = "sunbird";
    startupWMClass = "com.discord.libdiscord";
    terminal = false;
    categories = [
      "Network"
      "InstantMessaging"
    ];
    mimeTypes = [ "x-scheme-handler/discord" ];
  };

  linuxGateOnlyDesktopItem = makeDesktopItem {
    name = "sunbird-gate-only";
    desktopName = "Sunbird (access gate only)";
    comment = "Discord Phoenix past the access gate, without plugins";
    exec = "sunbird --no-runtime %U";
    icon = "sunbird";
    terminal = false;
    categories = [
      "Network"
      "InstantMessaging"
    ];
  };

  linuxPkg = stdenvNoCC.mkDerivation {
    pname = "sunbird";
    inherit version;
    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin" \
        "$out/share/applications" \
        "$out/share/icons/hicolor/scalable/apps"

      ln -s "${discordPhoenixLinux}/bin/discord-phoenix" "$out/bin/discord-phoenix"
      ln -s "${linuxLauncher}" "$out/bin/sunbird"
      cp "${linuxDesktopItem}/share/applications/sunbird.desktop" "$out/share/applications/"
      cp "${linuxGateOnlyDesktopItem}/share/applications/sunbird-gate-only.desktop" "$out/share/applications/"
      cp "${./sunbird.svg}" "$out/share/icons/hicolor/scalable/apps/sunbird.svg"

      runHook postInstall
    '';

    meta = {
      description = "Sunbird client modification and launcher for Discord Phoenix";
      homepage = "https://sunbird.tools/";
      license = lib.licenses.eupl12;
      mainProgram = "sunbird";
      platforms = [ "x86_64-linux" ];
    };
  };

  # ---------------------------------------------------------------------------
  # macOS (nix-darwin): bundled Discord Phoenix.app + Sunbird.app launcher
  # ---------------------------------------------------------------------------
  darwinPkg = stdenvNoCC.mkDerivation {
    pname = "sunbird";
    inherit version src;

    nativeBuildInputs = [
      unzip
      librsvg
      libicns
    ];

    dontUnpack = true;
    dontFixup = true;
    dontStrip = true;
    dontPatchShebangs = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/share/sunbird" \
        "$out/Applications/Sunbird.app/Contents/MacOS" \
        "$out/Applications/Sunbird.app/Contents/Resources" \
        "$out/bin"

      unzip -q "$src" -d "$out/share/sunbird"

      # Build Sunbird.icns purely from the SVG mark.
      workdir="$(mktemp -d)"
      for size in 16 32 128 256 512; do
        rsvg-convert -w "$size" -h "$size" "${./sunbird.svg}" -o "$workdir/icon_$size.png"
      done
      png2icns "$out/Applications/Sunbird.app/Contents/Resources/Sunbird.icns" \
        "$workdir/icon_16.png" \
        "$workdir/icon_32.png" \
        "$workdir/icon_128.png" \
        "$workdir/icon_256.png" \
        "$workdir/icon_512.png"
      rm -rf "$workdir"

      cat >"$out/Applications/Sunbird.app/Contents/Info.plist" <<'PLIST'
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
         <key>CFBundleExecutable</key><string>sunbird</string>
         <key>CFBundleIdentifier</key><string>tools.sunbird.launcher</string>
         <key>CFBundleName</key><string>Sunbird</string>
         <key>CFBundleDisplayName</key><string>Sunbird</string>
         <key>CFBundleIconFile</key><string>Sunbird</string>
         <key>CFBundlePackageType</key><string>APPL</string>
         <key>CFBundleShortVersionString</key><string>${version}</string>
         <key>LSMinimumSystemVersion</key><string>13.0</string>
         <key>LSUIElement</key><true/>
      </dict>
      </plist>
      PLIST

      cp "${./sunbird-macos.sh}" "$out/Applications/Sunbird.app/Contents/MacOS/sunbird"
      substituteInPlace "$out/Applications/Sunbird.app/Contents/MacOS/sunbird" \
        --replace-fail "@out@" "$out"

      chmod +x "$out/Applications/Sunbird.app/Contents/MacOS/sunbird"

      cat >"$out/bin/sunbird" <<EOF
      #!/bin/sh
      exec "$out/Applications/Sunbird.app/Contents/MacOS/sunbird" "\$@"
      EOF
      chmod +x "$out/bin/sunbird"

      runHook postInstall
    '';

    meta = {
      description = "Sunbird client modification and launcher for Discord Phoenix";
      homepage = "https://sunbird.tools/";
      license = lib.licenses.eupl12;
      mainProgram = "sunbird";
      platforms = [ "aarch64-darwin" ];
    };
  };
in
if isDarwin then darwinPkg else linuxPkg
