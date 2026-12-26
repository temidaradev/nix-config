{ pkgs, lib, ... }:
let
  user = "temidaradev";
  editor = import ./helix.nix { inherit pkgs; };
  quickshellSettings = pkgs.writeText "quickshell-settings.json" (builtins.toJSON (import ./dotfiles/quickshell-settings.nix {
    laptop = true;
  }));
  home = pkgs.runCommand "aurora-home" { } ''
    mkdir -p "$out/.config/"{helix,btop,kitty,ghostty,nushell,hypr,quickshell,wayvr/conf.d}
    cp ${./dotfiles/zshrc} "$out/.zshrc"
    cp ${./dotfiles/btop.conf} "$out/.config/btop/btop.conf"
    cp ${./dotfiles/kitty}/* "$out/.config/kitty/"
    cp ${./dotfiles/ghostty}/* "$out/.config/ghostty/"
    cp ${./dotfiles/nushell}/* "$out/.config/nushell/"
    cp ${./dotfiles/hypr/hyprland.lua} "$out/.config/hypr/hyprland.lua"
    cp ${./dotfiles/wayvr/conf.d/00-aurora-defaults.json5} "$out/.config/wayvr/conf.d/00-aurora-defaults.json5"
    cp -r ${./dotfiles/quickshell}/. "$out/.config/quickshell/"
    cp ${quickshellSettings} "$out/.config/quickshell/settings.json"
    # launcher emoji: "char<TAB>name", without the skin-tone variants
    awk -F'# ' '/; fully-qualified/ && !/skin tone/ { split($2, a, " E[0-9.]+ "); print a[1] "\t" a[2] }' \
      ${pkgs.unicode-emoji}/share/unicode/emoji/emoji-test.txt > "$out/.config/quickshell/emoji.tsv"
    [ -s "$out/.config/quickshell/emoji.tsv" ]
    cp ${./dotfiles/wallpaper.png} "$out/.config/quickshell/wallpaper.png"
    mkdir -p "$out/Pictures/Wallpapers"
    cp ${./dotfiles/wallpaper.png} "$out/Pictures/Wallpapers/aurora.png"
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (file: spec: "cp ${spec.generator spec.value} \"$out/.config/${file}\"") editor
    )}
  '';
in
{
  imports = [
    ./shell.nix
    ./plasma.nix
    ./claude-code.nix
    ./cliproxy.nix
  ];
  system.build.auroraHome = home;
  systemd.user.services.aurora-dotfiles = {
    description = "Install Aurora terminal and editor settings";
    wantedBy = [ "default.target" "graphical-session-pre.target" ];
    before = [ "graphical-session-pre.target" "graphical-session.target" ];
    unitConfig.ConditionUser = user;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash ${./install.sh} ${home}";
    };
    path = [
      pkgs.coreutils
      pkgs.diffutils
    ];
  };
}
