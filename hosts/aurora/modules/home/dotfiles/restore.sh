#!/usr/bin/env bash
set -euo pipefail
backup="$HOME/.local/state/aurora-dotfiles/${1:?Supply the backup timestamp}"
[[ $1 =~ ^[0-9]{8}-[0-9]{6}$ && -f "$backup/.config/kwinrc" ]] || exit 1
save=$(mktemp -d "$HOME/.local/state/aurora-dotfiles/pre-restore.XXXXXXXX")
cd "$HOME"
trap 'systemctl --user start plasma-plasmashell.service' EXIT
systemctl --user stop plasma-plasmashell.service
for path in .config/{kdeglobals,kwinrc,plasmashellrc,plasma-org.kde.plasma.desktop-appletsrc,kitty,btop/btop.conf} .zshrc .local/share/wallpapers/thinkpad-aurora.png; do
  if [[ -e "$backup/$path" ]] || grep -Fxq "$path" "$backup/absent" 2>/dev/null; then
    mkdir -p "$save/$(dirname "$path")"
    if [[ -e $path ]]; then mv "$path" "$save/$path"; fi
    if [[ -e "$backup/$path" ]]; then cp -a "$backup/$path" "$path"; fi
  fi
done
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure
