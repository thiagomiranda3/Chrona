#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-2.5.0}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
if [[ -n "${CHRONA_WIDGET_TEAM_ID:-}" ]]; then
  if [[ "${SIGN_IDENTITY:--}" == "-" || ! "$CHRONA_WIDGET_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Widget sharing requires a signing identity and its ten-character team ID" >&2
    exit 2
  fi
fi
args=(-project Chrona.xcodeproj -scheme Chrona -configuration Release
      -destination 'generic/platform=macOS' -derivedDataPath .build/xcode
      -clonedSourcePackagesDirPath .build/SourcePackages CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then args+=('ARCHS=arm64 x86_64'); else args+=("ARCHS=$(uname -m)"); fi
if [[ -n "${CHRONA_WIDGET_TEAM_ID:-}" ]]; then
  args+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) CHRONA_WIDGET_SHARING')
fi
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
widget_entitlements=Widget/Widget.entitlements
app_sign=("${sign[@]}")
if [[ -n "${CHRONA_WIDGET_TEAM_ID:-}" ]]; then
  signing_dir=$(mktemp -d)
  trap 'rm -rf "$signing_dir"' EXIT
  group="$CHRONA_WIDGET_TEAM_ID.io.github.thiagomiranda3.Chrona.summary"
  widget_entitlements="$signing_dir/widget.plist"
  cp Widget/Widget.entitlements "$widget_entitlements"
  plutil -create xml1 "$signing_dir/app.plist"
  for plist in "$signing_dir/app.plist" "$widget_entitlements"; do
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups array" "$plist"
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups:0 string $group" "$plist"
  done
  app_sign+=(--entitlements "$signing_dir/app.plist")
fi
codesign "${sign[@]}" --entitlements "$widget_entitlements" "$widget"
codesign "${sign[@]}" "$app/Contents/Helpers/chrona-mcp"
codesign "${app_sign[@]}" "$app"
if [[ -n "${CHRONA_WIDGET_TEAM_ID:-}" ]]; then
  for target in "$widget" "$app"; do
    codesign -dv "$target" 2>&1 | grep -Fx "TeamIdentifier=$CHRONA_WIDGET_TEAM_ID"
  done
fi
codesign --verify --strict --deep "$app"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  for executable in "$app/Contents/MacOS/Chrona" "$app/Contents/Helpers/chrona-mcp"; do
    archs=$(lipo -archs "$executable")
    [[ "$archs" == *arm64* && "$archs" == *x86_64* ]]
  done
fi
