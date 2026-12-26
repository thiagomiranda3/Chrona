#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-2.0.0}"
if [[ -n "${NOTARY_PROFILE:-}" && "${SIGN_IDENTITY:--}" == "-" ]]; then
  echo "Notarization requires a Developer ID Application signing identity." >&2
  exit 2
fi
scripts/build.sh "$version"
cd dist
base="Chrona-$version"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent Chrona.app "$stage/submission.zip"
  xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  rm "$stage/submission.zip"
  xcrun stapler staple Chrona.app
  xcrun stapler validate Chrona.app
  spctl --assess --type execute Chrona.app
fi
ditto Chrona.app "$stage/Chrona.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Chrona -srcfolder "$stage" -format UDZO "$base.dmg"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  codesign --timestamp --sign "$SIGN_IDENTITY" "$base.dmg"
  xcrun notarytool submit "$base.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$base.dmg"
  xcrun stapler validate "$base.dmg"
fi
ditto -c -k --keepParent Chrona.app "$base.zip"
shasum -a 256 "$base.dmg" "$base.zip" > SHA256SUMS
