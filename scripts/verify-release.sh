#!/bin/bash
# Inspect the shipped archives without opening the app or touching a user's history.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
cd "${2:-dist}"
base="Chrona-$version"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
shasum -a 256 "$base.dmg" "$base.zip" > "$tmp/expected"
diff -u "$tmp/expected" SHA256SUMS
hdiutil verify -quiet "$base.dmg"
ditto -x -k "$base.zip" "$tmp"
app="$tmp/Chrona.app"
widget="$app/Contents/PlugIns/ChronaWidget.appex"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$widget"; do
  actual=$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")
  if [[ "$actual" != "$version" ]]; then
    echo "Expected $version, found $actual in $(basename "$bundle")" >&2
    exit 1
  fi
done
for executable in "$app/Contents/MacOS/Chrona" "$app/Contents/Helpers/chrona-mcp" "$widget/Contents/MacOS/ChronaWidget"; do
  archs=" $(lipo -archs "$executable") "
  if [[ "$archs" != *" arm64 "* || "$archs" != *" x86_64 "* ]]; then
    echo "Incomplete architecture support in $(basename "$executable") $archs" >&2
    exit 1
  fi
done
echo "Verified Chrona $version checksums, disk image, ZIP code signatures, bundle versions and universal binaries."
