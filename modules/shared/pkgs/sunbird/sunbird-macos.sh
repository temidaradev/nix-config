#!/bin/sh
set -eu

site="${SUNBIRD_SITE:-https://assets.sunbird.tools}"
home="$HOME/Library/Application Support/Sunbird"
discord="@out@/share/sunbird/Discord Phoenix.app"
icon="@out@/Applications/Sunbird.app/Contents/Resources/Sunbird.icns"
if [ -d "/Applications/Nix Apps/Sunbird.app" ]; then
   app="/Applications/Nix Apps/Sunbird.app"
else
   app="@out@/Applications/Sunbird.app"
fi
copy="$home/Sunbird.app"

case "$site" in
   https://*) proto='=https' ;;
   http://127.0.0.1 | http://127.0.0.1[:/]* | http://localhost | http://localhost[:/]*) proto='=http' ;;
   *)
      echo "SUNBIRD_SITE must be https:// or a localhost server, not $site" >&2
      exit 1
      ;;
esac

mkdir -p "$home"

exe=$(/usr/bin/plutil -extract CFBundleExecutable raw "$discord/Contents/Info.plist" 2>/dev/null || echo Discord)
arch=arm64
case $(/usr/bin/file -b "$discord/Contents/MacOS/$exe" 2>/dev/null) in
   *arm64*) ;;
   *x86_64*) arch=x86_64 ;;
esac
[ "$(/usr/bin/uname -m)" = x86_64 ] && arch=x86_64
loader_fits() { /usr/bin/file -b "$home/libphoenix.dylib" 2>/dev/null | /usr/bin/grep -q "$arch"; }

brand=4
fetch() { /usr/bin/curl -fsSL --proto "$proto" --proto-redir =https "$@" 2>/dev/null; }
crc32() { /usr/bin/gzip -c <"$1" | /usr/bin/tail -c8 | /usr/bin/od -An -N4 -tu4 | /usr/bin/tr -d ' \n'; }
fail() {
   /usr/bin/osascript -e 'on run argv' -e 'display alert "Sunbird" message (item 1 of argv)' \
      -e 'end run' -- "$1" >/dev/null 2>&1 || true
   echo "$1" >&2
   exit 1
}

conf="${LIBDISCORD_DATA_DIR:-$HOME/Library/Application Support/libdiscord}/sunbird/launcher.conf"
manifest=""
version=""
if [ "${1:-}" = --update ] || ! loader_fits ||
   ! /usr/bin/grep -qx 'auto_update=false' "$conf" 2>/dev/null; then
   manifest=$(fetch --max-time 5 "$site/version.json" || true)
   version=$(printf '%s\n' "$manifest" | /usr/bin/sed -n 's/.*"loader": *"\([^"]*\)".*/\1/p')
fi

if [ -n "$version" ] && { ! loader_fits || [ "$version" != "$(/bin/cat "$home/version" 2>/dev/null || true)" ]; }; then
   want=$(printf '%s\n' "$manifest" | /usr/bin/sed -n "s/.*\"libphoenix-macos-$arch.dylib\": *\([0-9]*\).*/\1/p")
   tmp=$(/usr/bin/mktemp "$home/libphoenix.dylib.XXXXXX")
   if fetch --max-time 60 -o "$tmp" "$site/plugins/libphoenix-macos-$arch.dylib" &&
      [ -n "$want" ] && [ "$(crc32 "$tmp")" = "$want" ]; then
      /bin/mv "$tmp" "$home/libphoenix.dylib"
      echo "$version" >"$home/version"
   else
      /bin/rm -f "$tmp"
   fi
fi
[ "${1:-}" = --update ] && exit 0
[ -d "$discord" ] || fail "Discord Phoenix is missing from $discord."

bundle_version() { /usr/bin/plutil -extract CFBundleVersion raw "$1/Contents/Info.plist" 2>/dev/null || true; }
version_gt() {
   [ -n "$1" ] && [ -n "$2" ] && /usr/bin/awk -v a="$1" -v b="$2" 'BEGIN {
      na = split(a, pa, "."); nb = split(b, pb, ".");
      n = (na > nb) ? na : nb;
      for (i = 1; i <= n; i++) {
         va = pa[i] + 0; vb = pb[i] + 0;
         if (va != vb) exit (va > vb) ? 0 : 1;
      }
      exit 1;
   }'
}
needs_rebuild() {
   [ "$stamp" != "$(/bin/cat "$home/stamp" 2>/dev/null || true)" ] ||
      ! /usr/bin/codesign -dv "$copy" 2>&1 | /usr/bin/grep -q 'Signature=adhoc'
}

# Store path changes whenever the Nix-managed Discord Phoenix build updates.
stamp="$discord brand $brand"
if needs_rebuild; then
   lock="$home/rebuild.lock"
   locked=""
   for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      if /bin/mkdir "$lock" 2>/dev/null; then
         locked=1
         trap '/bin/rm -rf "$lock"' EXIT INT TERM
         break
      fi
      if [ -n "$(/usr/bin/find "$lock" -maxdepth 0 -mmin +5 2>/dev/null)" ]; then
         /bin/rm -rf "$lock"
         continue
      fi
      /bin/sleep 0.5
   done
   if [ -n "$locked" ] && needs_rebuild; then
      source="$discord"
      if [ -d "$copy" ] && version_gt "$(bundle_version "$copy")" "$(bundle_version "$discord")"; then
         source="$copy"
      fi
      tmp=$(/usr/bin/mktemp -d "$home/Sunbird.XXXXXX")
      new="$tmp/Sunbird.app"
      /usr/bin/ditto "$source" "$new" || { /bin/rm -rf "$tmp"; fail "Couldn't copy Discord Phoenix."; }
      # Nix store sources are read-only; make the working copy writable before patching/signing.
      /bin/chmod -R u+w "$new"
      /usr/bin/xattr -cr "$new" || true

      plist="$new/Contents/Info.plist"
      /usr/bin/plutil -replace CFBundleName -string Sunbird "$plist" &&
         /usr/bin/plutil -replace CFBundleDisplayName -string Sunbird "$plist" &&
         { /usr/bin/plutil -extract LSEnvironment xml1 -o - "$plist" >/dev/null 2>&1 ||
            /usr/bin/plutil -insert LSEnvironment -xml '<dict/>' "$plist"; } &&
         /usr/bin/plutil -replace LSEnvironment.DYLD_INSERT_LIBRARIES -string "$home/libphoenix.dylib" "$plist" &&
         /usr/bin/plutil -replace LSEnvironment.SUNBIRD -string "$app" "$plist" ||
         { /bin/rm -rf "$tmp"; fail "Couldn't configure Sunbird's Info.plist."; }

      if [ -f "$icon" ]; then
         /bin/cp "$icon" "$new/Contents/Resources/Sunbird.icns"
         /usr/bin/plutil -remove CFBundleIconName "$plist" 2>/dev/null || true
         /usr/bin/plutil -replace CFBundleIconFile -string Sunbird "$plist"
      fi

      if ! /usr/bin/codesign --force --sign - "$new" >/dev/null 2>&1; then
         /bin/rm -rf "$tmp"
         fail "Couldn't sign the copy of Discord Phoenix."
      fi
      /bin/rm -rf "$copy" "$home/Discord.app"
      /bin/mv "$new" "$copy"
      /bin/rmdir "$tmp"
      echo "$stamp" >"$home/stamp"
      /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$copy" 2>/dev/null || true
   fi
   if [ -n "$locked" ]; then
      /bin/rm -rf "$lock"
      trap - EXIT INT TERM
   fi
fi

[ -f "$home/libphoenix.dylib" ] ||
   fail "Sunbird hasn't been downloaded yet. Check your connection and open Sunbird again."

pids=""
sunbird=""
for pid in $(/bin/ps -axo pid=,comm= | /usr/bin/awk \
   -v phoenix="$discord/Contents/MacOS/$exe" -v copy="$copy/Contents/MacOS/$exe" \
   '{ pid = $1; sub(/^ *[0-9]+ /, ""); if ($0 == phoenix || $0 == copy) print pid }'); do
   pids="$pids $pid"
   /usr/sbin/lsof -p "$pid" 2>/dev/null | /usr/bin/grep -q libphoenix && sunbird=1
done
if [ -n "$pids" ] && [ -z "$sunbird" ]; then
   kill $pids 2>/dev/null || true
   for _ in 1 2 3 4 5 6 7 8 9 10; do
      alive=""
      for pid in $pids; do kill -0 "$pid" 2>/dev/null && alive=1; done
      [ -z "$alive" ] && break
      /bin/sleep 0.5
   done
fi
exec /usr/bin/open -a "$copy" --args "$@"
