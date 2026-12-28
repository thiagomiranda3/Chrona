#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-2.4.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
args=(-project Chrona.xcodeproj -scheme Chrona -configuration Release
      -destination 'generic/platform=macOS' -derivedDataPath .build/xcode
      -clonedSourcePackagesDirPath .build/SourcePackages CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then args+=('ARCHS=arm64 x86_64'); else args+=("ARCHS=$(uname -m)"); fi
xcodebuild "${args[@]}" -quiet build
bin=.build/xcode/Build/Products/Release
app=dist/.build.noindex/Chrona.app
rm -rf "$app"
mkdir -p "$(dirname "$app")"
ditto "$bin/Chrona.app" "$app"
mkdir -p "$app/Contents/Helpers"
cp "$bin/chrona-mcp" "$app/Contents/Helpers/"
cp LICENSE "$app/Contents/Resources/"
cp .build/SourcePackages/checkouts/GRDB.swift/LICENSE "$app/Contents/Resources/GRDB-LICENSE"
widget="$app/Contents/PlugIns/ChronaWidget.appex"
plutil -replace CFBundleShortVersionString -string "$version" "$widget/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${GITHUB_RUN_NUMBER:-1}" "$widget/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${GITHUB_RUN_NUMBER:-1}" "$app/Contents/Info.plist"
domains="$app/Contents/PlugIns/ChronaDomains.appex"
plutil -replace CFBundleShortVersionString -string "$version" "$domains/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${GITHUB_RUN_NUMBER:-1}" "$domains/Contents/Info.plist"
test -f "$domains/Contents/Resources/manifest.json"
identity="${SIGN_IDENTITY:--}"
sign=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then sign+=(--timestamp --options runtime); fi
codesign "${sign[@]}" --entitlements Safari/Domains.entitlements "$domains"
codesign "${sign[@]}" --entitlements Widget/Widget.entitlements "$widget"
codesign "${sign[@]}" "$app/Contents/Helpers/chrona-mcp"
codesign "${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  for executable in "$app/Contents/MacOS/Chrona" "$app/Contents/Helpers/chrona-mcp"; do
    archs=$(lipo -archs "$executable")
    [[ "$archs" == *arm64* && "$archs" == *x86_64* ]]
  done
fi
