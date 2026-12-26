#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -quiet -project Companions/ChronaCompanions.xcodeproj -scheme ChronaPhone -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/companions CODE_SIGNING_ALLOWED=NO build
app=.build/companions/Build/Products/Release-iphoneos/ChronaPhone.app
test -x "$app/ChronaPhone"
test -x "$app/Watch/ChronaWatch.app/ChronaWatch"
plutil -extract WKCompanionAppBundleIdentifier raw "$app/Watch/ChronaWatch.app/Info.plist" | grep -qx 'io.github.thiagomiranda3.Chrona.phone'
echo 'iPhone app and embedded watchOS app built without signing.'
