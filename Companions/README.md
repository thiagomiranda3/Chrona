# Chrona for iPhone and Apple Watch

These native companion targets are source builds. The macOS release contains the Mac application only. The iPhone and Apple Watch require their own signing and provisioning. The commands below build without signing and verify that the iPhone application embeds the watch application.

```sh
scripts/check-companions.sh
open Companions/ChronaCompanions.xcodeproj
```

Use the ChronaPhone scheme with iOS 17 or newer and watchOS 10 or newer. For device installation, configure your team for both targets and choose unique, related bundle identifiers. The watch target's WKCompanionAppBundleIdentifier must match the iPhone identifier. The Xcode project is generated from Companions/project.yml. Use XcodeGen from that directory when adding sources.

## Data flow

1. On the Mac, open Reports for the desired mode and date range and choose Save mobile summary. The JSON contains the mode, creation date, recorded daily totals, focus seconds and switch count. It omits app names, project names, domains, workspace metadata and raw events. Keep the file private.
2. Transfer the file yourself, for example with AirDrop. On iPhone, choose Import Mac summary. The newest manual import replaces the stored snapshot for its mode. Switch between Personal and Professional independently. This is an offline snapshot viewer.
3. Sharing the selected summary with a paired Watch is optional. WatchConnectivity sends the selected snapshot when enabled. The Watch retains one summary at a time. Turning off sharing requests removal on the next delivery. Delete the original file separately.
4. Start and stop 25-minute rounds and five-minute breaks on the phone or watch. Only the latest timer state is transferred using WatchConnectivity. Delivery depends on device connectivity. Timer controls operate independently of historical app time.
5. Optional Apple Handoff advertises the phase, mode and end time of a live timer between signed Mac and phone builds with matching Apple team and Handoff configuration. Enable this on both devices and select the same mode. Continue a timer while the receiving timer is idle. Stop the original after continuing. Chrona rejects expired transfers, unknown modes and durations over four hours. The Mac requires an enabled mode within permitted tracking hours.

Local validation covers compilation, embedding and the portable data contract. On-device pairing, delivery, Handoff, UI accessibility and distribution need a provisioned device test. No App Store or TestFlight release is included.
