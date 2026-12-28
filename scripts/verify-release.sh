#!/bin/bash
# Inspect the shipped archives without opening the app or touching a user's history.
set -euo pipefail
phase="read version"
trap 'echo "Archive verification failed during $phase at line $LINENO" >&2' ERR
cd "$(dirname "$0")/.."
version="${1:-$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
cd "${2:-dist}"
base="Chrona-$version"
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
volume="$tmp/image"
mounted=false
cleanup() {
  if [[ $mounted == true ]] || is_mounted; then
    hdiutil detach -quiet "$volume" || { echo "Could not unmount $volume" >&2; exit 1; }
  fi
  rm -rf "$tmp"
}
is_mounted() {
  /sbin/mount | grep -F " on $volume (" > /dev/null
}
# Never retry against a mount point occupied by a partially successful attach.
# Every attempt must pass the original disk image checks before extraction.
check_disk_image() {
  local action=$1 attempt
  shift
  phase="hdiutil $action"
  for attempt in 1 2 3; do
    echo "Disk image $action, attempt $attempt"
    if hdiutil "$action" "$@"; then return 0; fi
    if is_mounted || [[ $attempt -eq 3 ]]; then
      echo "Could not $action $base.dmg (attempt $attempt)" >&2
      return 1
    fi
    sleep "$attempt"
  done
}
trap cleanup EXIT
phase="checksums"
echo "Checking both archive digests"
shasum -a 256 "$base.dmg" "$base.zip" > "$tmp/expected"
diff -u "$tmp/expected" SHA256SUMS
check_disk_image verify "$base.dmg"
mkdir "$volume"
check_disk_image attach -readonly -nobrowse -noautoopen -mountpoint "$volume" "$base.dmg"
mounted=true
phase="Applications link"
if [[ ! -L "$volume/Applications" || "$(readlink "$volume/Applications")" != /Applications ]]; then
  echo "Invalid Applications shortcut on the disk image" >&2
  exit 1
fi
phase="ZIP extraction"
ditto -x -k "$base.zip" "$tmp/unpacked"
zip="$tmp/unpacked/Chrona.app"
image="$volume/Chrona.app"
for app in "$zip" "$image"; do
  phase="signature verification for $app"
  echo "Checking $app"
  codesign --verify --deep --strict "$app"
  for bundle in "$app" "$app/Contents/PlugIns/ChronaWidget.appex" "$app/Contents/PlugIns/ChronaDomains.appex"; do
    phase="version check for $bundle"
    actual=$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")
    if [[ "$actual" != "$version" ]]; then
      echo "Expected $version, found $actual in $(basename "$bundle")" >&2
      exit 1
    fi
  done
done
for file in MacOS/Chrona Helpers/chrona-mcp PlugIns/ChronaWidget.appex/Contents/MacOS/ChronaWidget PlugIns/ChronaDomains.appex/Contents/MacOS/ChronaDomains; do
  phase="matching architectures and contents of $file"
  cmp "$zip/Contents/$file" "$image/Contents/$file"
  archs=" $(lipo -archs "$zip/Contents/$file") "
  if [[ "$archs" != *" arm64 "* || "$archs" != *" x86_64 "* ]]; then
    echo "Incomplete architecture support in $(basename "$file") $archs" >&2
    exit 1
  fi
done
echo "Verified Chrona $version checksums, disk image, signatures, versions and matching universal binaries in both archives."
