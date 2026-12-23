# Adapted from temidaradev/nix-config. Sunbird's Linux ARM64 distribution
# tracks a separate development build (assets.sunbird.tools/discord.json).
{
  lib,
  stdenvNoCC,
  fetchurl,
  appimageTools,
  makeDesktopItem,
  brotli,
  gnutar,
}:
let
  version = "0.1.0.2498";
  src = fetchurl {
    url = "https://development.dl2.discordapp.net/distro/phoenix/development/linux/arm64/2.0.1/full.distro";
    sha256 = "466a3781634ec3bce500a48c5858321433b55983c0076705751013c4d832cc74";
  };
  loader = fetchurl {
    url = "https://assets.sunbird.tools/plugins/libphoenix-linux-aarch64.so";
    sha256 = "791bfe7db6180f48129648fc2cbacc350bd5cb1c1b85042cb1c4eaf7303993bf";
  };
  discordPhoenixUnpacked = stdenvNoCC.mkDerivation {
    pname = "discord-phoenix-unpacked";
    inherit version src;

    nativeBuildInputs = [
      brotli
      gnutar
    ];

    dontUnpack = true;
    dontFixup = true;
    dontStrip = true;
    dontPatchShebangs = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out"
      brotli -dc "$src" | tar -xf - -C "$out" --strip-components=1 files

      # appimageTools.wrapAppImage runs AppRun from this directory.
      cat >"$out/AppRun" <<'EOF'
      #!/bin/sh
      here="$(dirname "$(readlink -f "$0")")"
      export LD_PRELOAD="${loader}"
      exec "$here/bin/discord-phoenix" "$@"
      EOF
      chmod +x "$out/AppRun"

      # Sunbird reads the running Phoenix version from APPDIR's desktop entry
      # (the AppImage runtime used to provide this file).
      cat >"$out/com.discord.libdiscord.desktop" <<EOF
      [Desktop Entry]
      Type=Application
      Name=Discord Phoenix
      Exec=discord-phoenix %u
      Icon=com.discord.libdiscord
      StartupWMClass=com.discord.libdiscord
      Terminal=false
      Categories=Network;InstantMessaging;
      X-AppImage-Version=${version}
      EOF

      runHook postInstall
    '';
  };

  discordPhoenixLinux = appimageTools.wrapAppImage {
    pname = "discord-phoenix";
    inherit version;
    contents = discordPhoenixUnpacked;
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
      ln -s discord-phoenix "$out/bin/sunbird"
      cp "${linuxDesktopItem}/share/applications/sunbird.desktop" "$out/share/applications/"
      cp "${./sunbird.svg}" "$out/share/icons/hicolor/scalable/apps/sunbird.svg"

      runHook postInstall
    '';

    meta = {
      description = "Sunbird client modification and launcher for Discord Phoenix";
      homepage = "https://sunbird.tools/";
      license = lib.licenses.eupl12;
      mainProgram = "sunbird";
      platforms = [ "aarch64-linux" ];
    };
  };
in
linuxPkg
