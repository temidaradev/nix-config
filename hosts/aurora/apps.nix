{
  pkgs,
  lib,
  kopuz,
  ...
}:
let
  zedWrapped = pkgs.symlinkJoin {
    name = "zed-editor-aurora";
    paths = [ pkgs.zed-editor ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for bin in "$out/bin/zeditor" "$out/bin/zed"; do
        if [ -e "$bin" ]; then
          wrapProgram "$bin" --set-default WGPU_BACKEND gl
        fi
      done
    '';
  };
in
{
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "claude-code"
      "vscode"
    ];
  environment.systemPackages = with pkgs; [
    (callPackage ./pkgs/helium.nix { })
    (callPackage ./pkgs/sunbird { })
    (makeDesktopItem {
      name = "tailscale-systray";
      desktopName = "Tailscale";
      exec = "tailscale systray";
      icon = "network-vpn";
      categories = [ "Network" ];
    })
    (import ./pkgs/kopuz.nix {
      inherit kopuz;
      system = pkgs.stdenv.hostPlatform.system;
    })
    ghostty
    vscode
    zedWrapped
  ];
}
