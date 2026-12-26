#!/usr/bin/env bash
# Seed editable files and upgrade only unchanged copies on future logins.
set -euo pipefail
umask 077
bundle=${1:?missing home bundle}
state="${XDG_STATE_HOME:-$HOME/.local/state}/aurora-dotfiles"
backup="$state/home-$(date +%Y%m%d-%H%M%S)-$$"
shopt -s dotglob globstar
for src in "$bundle"/**/*; do
  [[ -f $src ]] || continue
  rel=${src#"$bundle"/}
  dest="$HOME/$rel"
  prior="$state/managed/$rel"
  if [[ -L $dest ]] || { [[ -e $dest ]] && ! cmp -s "$src" "$dest" && ! cmp -s "$dest" "$prior"; }; then
    echo "Keeping local file $rel"
    continue
  fi
  if ! cmp -s "$src" "$dest"; then
    if [[ -f $dest ]]; then install -Dm600 "$dest" "$backup/$rel"; fi
    # Swap in one step: Hyprland and Quickshell watch these files.
    install -Dm600 "$src" "$dest.new~"
    mv -f "$dest.new~" "$dest"
  fi
  install -Dm600 "$src" "$prior"
done
# Files an earlier version installed and this one dropped: back up and remove,
# but only copies that were never edited.
for prior in "$state/managed"/**/*; do
  [[ -f $prior ]] || continue
  rel=${prior#"$state/managed"/}
  [[ -e $bundle/$rel ]] && continue
  dest="$HOME/$rel"
  if [[ -f $dest && ! -L $dest ]] && cmp -s "$dest" "$prior"; then
    mkdir -p "$(dirname "$backup/$rel")"
    mv "$dest" "$backup/$rel"
  fi
  rm -f "$prior"
done
