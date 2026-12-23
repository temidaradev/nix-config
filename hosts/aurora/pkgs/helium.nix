{ appimageTools, fetchurl }:
let
  pname = "helium";
  version = "0.23.4.1";
  src = fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${version}/helium-${version}-arm64.AppImage";
    sha256 = "20ee7e574f5e4f8ca475f22d32fb5cef9c3136c5132ba36f09543c004156d9b4";
  };
  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;
  extraPkgs =
    pkgs: with pkgs; [
      libdrm
      libva
      mesa
      vulkan-loader
      wayland
    ];
  extraInstallCommands = ''
    install -Dm444 ${contents}/helium.desktop "$out/share/applications/helium.desktop"
    cp -r ${contents}/usr/share/icons "$out/share/"
    mv "$out/bin/helium" "$out/bin/.helium-unwrapped"
    cat > "$out/bin/helium" <<EOF
    #!/bin/sh
    exec "$out/bin/.helium-unwrapped" \
      --ozone-platform=wayland \
      --enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiIgnoreDriverChecks \
      "\$@"
    EOF
    chmod +x "$out/bin/helium"
  '';
}
