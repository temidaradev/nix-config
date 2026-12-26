{
  lib,
  stdenv,
  pkg-config,
  hyprland,
}:
stdenv.mkDerivation {
  pname = "hypr-kinetic-scroll";
  version = "0.2.0";

  src = ./.;

  nativeBuildInputs = [ pkg-config ];

  buildInputs = [
    hyprland.dev
  ] ++ hyprland.buildInputs;

  buildPhase = ''
    runHook preBuild
    $CXX -O2 -shared -fPIC -std=c++23 \
      main.cpp -o libhypr-kinetic-scroll.so \
      $(pkg-config --cflags hyprland pixman-1 libdrm wayland-server xkbcommon libinput)
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 libhypr-kinetic-scroll.so "$out/lib/libhypr-kinetic-scroll.so"
    runHook postInstall
  '';

  meta = {
    description = "120Hz compositor-level kinetic touchpad scrolling plugin for Hyprland";
    platforms = lib.platforms.linux;
  };
}
