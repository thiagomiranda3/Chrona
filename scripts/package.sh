#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-0.4.0}"
scripts/build.sh "$version"
cd dist
base="Chrona-$version"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto Chrona.app "$stage/Chrona.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Chrona -srcfolder "$stage" -format UDZO "$base.dmg"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$base.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$base.dmg"
fi
ditto -c -k --keepParent Chrona.app "$base.zip"
shasum -a 256 "$base.dmg" "$base.zip" > SHA256SUMS
