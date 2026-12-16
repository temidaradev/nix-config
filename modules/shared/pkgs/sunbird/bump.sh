#!/usr/bin/env bash
# Bump the pinned Discord Phoenix build in modules/shared/pkgs/sunbird/default.nix
# to the build Sunbird currently pins in its desktop manifest.
#
# The manifest (https://assets.sunbird.tools/discord.json) lists the supported
# linux-x86_64 and macos-aarch64 builds with their version, download URL and
# SHA-256. The package fetches those official Discord distro archives.
set -euo pipefail

manifest_url=${SUNBIRD_MANIFEST:-https://assets.sunbird.tools/discord.json}
flake=${NH_FLAKE:-$HOME/.dotfiles}
pkg="$flake/modules/shared/pkgs/sunbird/default.nix"
dry_run=

usage() {
  cat <<'USAGE'
usage: sunbird-bump [--dry-run]

Bump the Discord Phoenix build pinned in the dotfiles flake to the build
Sunbird's manifest currently supports. NH_FLAKE overrides the flake path.
USAGE
}

for arg in "$@"; do
  case "$arg" in
    -n | --dry-run) dry_run=1 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "sunbird-bump: unknown option '$arg'" >&2; usage >&2; exit 2 ;;
  esac
done

[ -f "$pkg" ] || {
  echo "sunbird-bump: $pkg not found (set NH_FLAKE)" >&2
  exit 1
}

current=$(sed -n 's/^[[:space:]]*version = "\([^"]*\)";/\1/p' "$pkg" | head -n 1)
[ -n "$current" ] || {
  echo "sunbird-bump: couldn't read the current version from $pkg" >&2
  exit 1
}

manifest=$(curl -fsSL --max-time 20 "$manifest_url") || {
  echo "sunbird-bump: couldn't fetch $manifest_url" >&2
  exit 1
}

field() {
  local key=$1
  printf '%s\n' "$manifest" |
    jq -r --arg key "$key" '.distros[$key] // empty | [.version, .url, .sha256] | @tsv'
}

linux=$(field linux-x86_64)
macos=$(field macos-aarch64)
[ -n "$linux" ] && [ -n "$macos" ] || {
  echo "sunbird-bump: $manifest_url has no linux-x86_64/macos-aarch64 distro" >&2
  exit 1
}

IFS=$'\t' read -r l_version l_url l_hex <<EOF
$linux
EOF
IFS=$'\t' read -r m_version m_url m_hex <<EOF
$macos
EOF

case "$l_version" in
  '' | *[!0-9.]* | .* | *. | *.*.*.*)
    echo "sunbird-bump: bad linux version '$l_version'" >&2
    exit 1
    ;;
esac
[ "$l_version" = "$m_version" ] || {
  echo "sunbird-bump: manifest versions disagree: linux $l_version, macos $m_version" >&2
  exit 1
}

# Mirrors the package: both hashes must be 64 hex characters.
for hex in "$l_hex" "$m_hex"; do
  case "$hex" in
    *[!0-9a-f]* | '')
      echo "sunbird-bump: invalid sha256 '$hex' in manifest" >&2
      exit 1
      ;;
  esac
  [ "${#hex}" -eq 64 ] || {
    echo "sunbird-bump: invalid sha256 '$hex' in manifest" >&2
    exit 1
  }
done

if [ "$l_version" = "$current" ]; then
  echo "sunbird-bump: Discord Phoenix $current is up to date"
  exit 0
fi

to_sri() { printf 'sha256-%s' "$(printf '%s' "$1" | basenc -d --base16 | basenc --base64 -w0)"; }
l_sri=$(to_sri "$l_hex")
m_sri=$(to_sri "$m_hex")

# The package URLs interpolate ${version}; keep that template instead of
# hard-coding the version into each URL.
l_url_tpl=${l_url//"$l_version"/'${version}'}
m_url_tpl=${m_url//"$m_version"/'${version}'}

if [ -n "$dry_run" ]; then
  echo "sunbird-bump: would update Discord Phoenix $current -> $l_version"
  echo "  linux:  $l_url  $l_sri"
  echo "  macos:  $m_url  $m_sri"
  exit 0
fi

tmp=$(mktemp "$pkg.XXXXXX")
trap 'rm -f "$tmp"' EXIT
awk \
  -v ver="$l_version" \
  -v lurl="$l_url_tpl" \
  -v lhash="$l_sri" \
  -v murl="$m_url_tpl" \
  -v mhash="$m_sri" '
  /^[[:space:]]*version = "/ && !seen_version {
    sub(/"[^"]*"/, "\"" ver "\"")
    seen_version = 1
  }
  /^[[:space:]]*x86_64-linux = \{/ { section = "linux" }
  /^[[:space:]]*aarch64-darwin = \{/ { section = "macos" }
  section == "linux" && /^[[:space:]]*url = "/ {
    sub(/"[^"]*"/, "\"" lurl "\"")
  }
  section == "linux" && /^[[:space:]]*hash = "/ {
    sub(/"[^"]*"/, "\"" lhash "\"")
  }
  section == "macos" && /^[[:space:]]*url = "/ {
    sub(/"[^"]*"/, "\"" murl "\"")
  }
  section == "macos" && /^[[:space:]]*hash = "/ {
    sub(/"[^"]*"/, "\"" mhash "\"")
  }
  { print }
' "$pkg" >"$tmp"

# Only replace the file once the rewrite actually changed the version and both
# hashes, so a parse failure can't leave a half-edited package.
if ! grep -q "version = \"$l_version\";" "$tmp" ||
  ! grep -q "hash = \"$l_sri\";" "$tmp" ||
  ! grep -q "hash = \"$m_sri\";" "$tmp"; then
  echo "sunbird-bump: failed to rewrite $pkg" >&2
  exit 1
fi

chmod --reference="$pkg" "$tmp"
mv "$tmp" "$pkg"
trap - EXIT

echo "sunbird-bump: updated Discord Phoenix $current -> $l_version"
