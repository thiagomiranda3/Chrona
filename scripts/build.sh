#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-0.1.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
args=(-c release)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then args+=(--arch arm64 --arch x86_64); fi
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)"
app=dist/Chrona.app
rm -rf "$app"
mkdir -p "$app/Contents/"{MacOS,Resources,Helpers}
cp Resources/Info.plist "$app/Contents/"
cp "$bin/Chrona" "$app/Contents/MacOS/"
cp "$bin/chrona-mcp" "$app/Contents/Helpers/"
cp LICENSE "$app/Contents/Resources/"
cp .build/checkouts/GRDB.swift/LICENSE "$app/Contents/Resources/GRDB-LICENSE"
if [[ -f Resources/Chrona.icns ]]; then cp Resources/Chrona.icns "$app/Contents/Resources/"; fi
for bundle in "$bin"/*.bundle; do
  if [[ -d "$bundle" ]]; then cp -R "$bundle" "$app/Contents/Resources/"; fi
done
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${GITHUB_RUN_NUMBER:-1}" "$app/Contents/Info.plist"
identity="${SIGN_IDENTITY:--}"
sign=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then sign+=(--timestamp --options runtime); fi
codesign "${sign[@]}" "$app/Contents/Helpers/chrona-mcp"
codesign "${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  for executable in "$app/Contents/MacOS/Chrona" "$app/Contents/Helpers/chrona-mcp"; do
    archs=$(lipo -archs "$executable")
    [[ "$archs" == *arm64* && "$archs" == *x86_64* ]]
  done
fi
