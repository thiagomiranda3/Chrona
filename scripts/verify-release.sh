#!/bin/bash
# Inspect the shipped archives without opening the app or touching a user's history.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
cd "${2:-dist}"
base="Chrona-$version"
tmp=$(mktemp -d)
volume="$tmp/image"
mounted=false
cleanup() {
  if [[ $mounted == true ]]; then
    hdiutil detach -quiet "$volume" || { echo "Could not unmount $volume" >&2; exit 1; }
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
shasum -a 256 "$base.dmg" "$base.zip" > "$tmp/expected"
diff -u "$tmp/expected" SHA256SUMS
hdiutil verify -quiet "$base.dmg"
mkdir "$volume"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$volume" "$base.dmg"
mounted=true
if [[ ! -L "$volume/Applications" || "$(readlink "$volume/Applications")" != /Applications ]]; then
  echo "Invalid Applications shortcut on the disk image" >&2
  exit 1
fi
ditto -x -k "$base.zip" "$tmp/unpacked"
zip="$tmp/unpacked/Chrona.app"
image="$volume/Chrona.app"
for app in "$zip" "$image"; do
  codesign --verify --deep --strict "$app"
  for bundle in "$app" "$app/Contents/PlugIns/ChronaWidget.appex" "$app/Contents/PlugIns/ChronaDomains.appex"; do
    actual=$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")
    if [[ "$actual" != "$version" ]]; then
      echo "Expected $version, found $actual in $(basename "$bundle")" >&2
      exit 1
    fi
  done
done
for file in MacOS/Chrona Helpers/chrona-mcp PlugIns/ChronaWidget.appex/Contents/MacOS/ChronaWidget PlugIns/ChronaDomains.appex/Contents/MacOS/ChronaDomains; do
  cmp "$zip/Contents/$file" "$image/Contents/$file"
  archs=" $(lipo -archs "$zip/Contents/$file") "
  if [[ "$archs" != *" arm64 "* || "$archs" != *" x86_64 "* ]]; then
    echo "Incomplete architecture support in $(basename "$file") $archs" >&2
    exit 1
  fi
done
echo "Verified Chrona $version checksums, disk image, signatures, versions and matching universal binaries in both archives."
