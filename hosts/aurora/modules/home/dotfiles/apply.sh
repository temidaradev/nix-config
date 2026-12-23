#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
layoutfile=plasma-org.kde.plasma.desktop-appletsrc
wall="$HOME/.local/share/wallpapers/thinkpad-aurora.png"
backup="$HOME/.local/state/aurora-dotfiles/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$backup"
echo "$backup"
activity=$(busctl --user call org.kde.ActivityManager /ActivityManager/Activities org.kde.ActivityManager.Activities CurrentActivity | cut -d'"' -f2)
[[ $activity =~ ^[a-f0-9-]{36}$ ]]
for path in .config/{kdeglobals,kwinrc,plasmashellrc,"$layoutfile",kitty,btop/btop.conf} .zshrc .local/share/wallpapers/thinkpad-aurora.png; do
  if [[ -e $HOME/$path ]]; then (cd "$HOME"; cp -a --parents "$path" "$backup"); else echo "$path" >> "$backup/absent"; fi
done
mkdir -p ~/.config/{kitty,btop}
cp kitty/* ~/.config/kitty/
install -m600 zshrc ~/.zshrc
install -m600 btop.conf ~/.config/btop/
install -Dm600 wallpaper.png "$wall"
while IFS='=' read -r key value; do
  group=General
  if [[ $key == activeFont ]]; then group=WM; fi
  kwriteconfig6 --file kdeglobals --group "$group" --key "$key" "$value"
done < fonts
kwriteconfig6 --file kdeglobals --group General --key TerminalApplication kitty
kwriteconfig6 --file kdeglobals --group General --key TerminalService kitty.desktop
count=$(busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager count)
for ((i=${count#u };i<7;i++)); do
  busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager createDesktop us "$i" "Desktop $((i+1))"
done
for pair in FocusPolicy=FocusFollowsMouse DelayFocusInterval=0 FocusStealingPreventionLevel=2 NextFocusPrefersMouse=true; do
  kwriteconfig6 --file kwinrc --group Windows --key "${pair%=*}" "${pair#*=}"
done
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure
service=plasma-plasmashell.service
trap 'systemctl --user start "$service"' EXIT
systemctl --user stop "$service"
sed -e "s/@ACTIVITY@/$activity/g" -e "s|@WALLPAPER@|$wall|g" layout > "$HOME/.config/$layoutfile"
for id in 159 183; do
  panel=(kwriteconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $id")
  "${panel[@]}" --key floating "$((id==159))"
  "${panel[@]}" --key panelOpacity 2
  "${panel[@]}" --key panelVisibility "$((id==159))"
  "${panel[@]}" --group Defaults --key thickness "$((id==159?44:42))"
done
kwriteconfig6 --file plasmashellrc --group PlasmaViews --group 'Panel 159' --key panelLengthMode 1
systemctl --user start "$service"
trap - EXIT
