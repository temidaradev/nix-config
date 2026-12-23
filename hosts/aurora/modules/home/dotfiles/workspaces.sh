#!/usr/bin/env bash
set -eu
accel=(busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel)
bind_workspace_key() {
  local owner result
  result=$("${accel[@]}" getGlobalShortcutsByKey i "$3")
  owner=$(cut -d'"' -f2 <<< "$result")
  if [[ $result != 'a(ssssssaiai) 0' && $owner != "$2" ]]; then
    echo "Key in use by $owner" >&2
    return 1
  fi
  "${accel[@]}" setForeignShortcutKeys 'asa(ai)' 4 "$1" "$2" "$1" "$2" 1 4 "$3" 0 0 0
  result=$("${accel[@]}" getGlobalShortcutsByKey i "$3")
  [[ $(cut -d'"' -f2 <<< "$result") == "$2" ]]
}
for i in {1..7}; do
  bind_workspace_key plasmashell "activate task manager entry $i" $((0x18000030+i))
  bind_workspace_key kwin "Switch to Desktop $i" $((0x10000030+i))
  bind_workspace_key kwin "Window to Desktop $i" $((0x14000030+i))
done
