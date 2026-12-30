# Chrona

[![Test and release](https://github.com/thiagomiranda3/Chrona/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/thiagomiranda3/Chrona/actions/workflows/release.yml)
[![License MIT](https://img.shields.io/badge/license-MIT-16887e)](LICENSE)

**Where did your time go?** Chrona lives in the macOS menu bar and counts the app in front. See what you used today, when you returned to a tool after weeks away, or how weekends compare with workdays. Free and open source, with no accounts, ads, subscriptions or paid features.

[Download for macOS](https://github.com/thiagomiranda3/Chrona/releases/latest) · [Changelog](CHANGELOG.md) · [Studio](docs/STUDIO.md) · [Personal and Professional](docs/MODES.md) · [MCP guide](docs/MCP.md) · [Roadmap](docs/PLAN.md) · [Status](docs/STATUS.md)

Choose Personal for habits and app insights, Professional for projects, client estimates and scheduled tracking, or use both at once. Each keeps its own history, preferences and permissions. Updating an existing installation keeps Personal active. Enable Professional under Settings → General → Manage modes.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/dashboard-light.png">
  <img alt="Chrona dashboard with fictional activity" src="docs/dashboard.png">
</picture>

[Menu bar preview](docs/menu.png) · [Timeline preview](docs/timeline.png) · [Insights preview in Portuguese](docs/insights.png) · [Reports preview](docs/reports.png)

Choose the system, light or dark theme and English or Brazilian Portuguese under Settings → General. On the overview, hover over a column for the category breakdown or click it to explore the corresponding time. Click an app or category to filter, then clear the filter using the chip under the title. Select an app in the menu bar ranking to open its profile for today, or click a chart bar to open that time interval.

In Timeline, each row shows when an app was in front. If more than six apps are visible, the five most used have their own rows and the rest share Others. Hover to inspect a time across all apps, click to zoom or drag in either direction to select an interval. With the map focused, use the arrow keys to inspect individual sessions and Return to zoom. Reset restores the full view. A gap means there is no matching session, which can also happen when using filters. Tiny gaps may merge visually at wide zoom levels. Inspection and totals use the underlying times.

In [Period comparison](docs/comparison.png), an ongoing period defaults to the same elapsed duration of the preceding period when available. Switch off Equal elapsed time to see the full previous period. The cutoff uses elapsed seconds, so local end times can differ across daylight saving changes. Custom starts and shorter previous periods use their original bounds. Choose Apps to rank absolute usage changes, including apps that only appear on one side.

Use the sliders beside Overview to show, hide or reorder sections. Drag across the chart to open a time range. With the chart focused, use the left and right arrow keys to inspect bars and Return to open one.

Open Applications and click an app name to see its hourly use, session lengths and direct switches to and from other apps. Select a neighboring app to follow the sequence or choose View sessions to inspect its timeline. You can also right-click a top app on the overview to open its profile.

Open [My routine](docs/DESKTOP.md#personal-routines) in Personal to compare planned blocks with recorded activity, check in on offline habits and review daily category budgets. [Professional timers](docs/DESKTOP.md#professional-timers) can start with one click from the menu.

Press **⌘K** to search the pages available in the current mode. Use the arrow keys and Return to open a result, or Escape to cancel. In [Daily review](docs/daily-review.png), compare today with the same weekday over the past four weeks through the current time. Chrona skips dates without activity and waits for two matching dates. Select a change to inspect the app, or check and correct flagged sessions without leaving the review.

In Professional, open [Tasks](docs/tasks.png) to time a task or record earlier work. Select an entry to correct or delete it. The combined total counts overlapping app and task seconds once. [How timers and backups work](docs/MODES.md#professional-tasks).

In the development build, use [Planner](docs/planner.png) to set priorities, estimates, repeat dates and subtasks. Open [Timesheet](docs/timesheet.png) for daily totals, billable hours, budgets, expenses and invoices. Use the client, workspace and project filters before exporting a PDF, CSV or review file. [Professional workflow and privacy](docs/MODES.md#planning-and-billing).

In the development build, [review updates](docs/DESKTOP.md#update-tasks-you-imported) from planning services and inspect [the entries behind an hours total](docs/DESKTOP.md#inspect-logged-hours). [Temporary checks](docs/DESKTOP.md#temporary-planning-checks) are optional. Each external write requires separate confirmation. Review the destination and fields when creating a [Linear issue](docs/DESKTOP.md#create-an-issue-from-planning), [ClickUp time entry](docs/DESKTOP.md#record-a-saved-task-in-clickup), [Xero draft](docs/DESKTOP.md#create-a-xero-draft) or [US QuickBooks invoice](docs/DESKTOP.md#create-a-quickbooks-invoice). These writes have been tested with simulated responses only.

In either mode, open Ask Chrona with ⌘K to try “Top apps this week” or “Time in Safari yesterday”. Questions use local app activity and a small English and Brazilian Portuguese vocabulary.

Applications shows how many listed apps have a specific category and what share of their time they account for. Automatic classification uses the macOS app category first, then Spotlight category identifiers, local bundle identifiers, app names with optional version numbers, and supported URL schemes and editor formats. Conflicting Spotlight categories and ambiguous formats stay open for review. On startup and after restore, Chrona revisits automatic categories and legacy Uncategorized rows. Other Apps remains open for review and does not increase the coverage figures. Legacy named categories stay in place because older versions did not record which were custom. In Edit rules, type your own category or choose Automatic to return to local detection.

To review apps with no specific match, clear the search and filters, choose All time and open [Review categories](docs/category-review.png). Include unused also shows apps without recorded time. Use the menu next to an app to correct a suggestion or fill a missing category. Choosing a category selects that row and saves a manual rule when you click Apply. Keep a suggested category unchanged for automatic updates. Review the projected coverage by app count and time before applying. Changes affect the full history of each selected app in this mode only.

In Insights, a quick return means switching to another app and directly back in under ten seconds. Select one of the three most frequently visited apps to open its profile. Switching between apps in the same focus group keeps the same context. The short-session percentage includes every recorded session under ten seconds within the selected period.

In Insights, select a week or longer to see average use by weekday. Each average includes days with recorded activity. The chart separates time inside and outside the hours set in Settings → Schedule. Overnight shifts belong to the day they start, so a Friday shift from 22:00 to 06:00 includes early Saturday morning.

## Install

macOS 14 or later, Apple Silicon or Intel. Download the DMG from a release, open it and drag Chrona into Applications. A ZIP and SHA-256 manifest are provided too. Public builds are ad hoc signed and have no Apple notarization. Gatekeeper may block the downloaded app. You can also build locally from the reviewed sources with Xcode.

When upgrading, make a backup in Settings → Data, quit the running copy from the menu bar and replace the app in Applications. Your local database stays in Application Support. You do not need to restore a backup for a normal upgrade.

On a new installation choose a mode to begin. Look for the clock (Personal) or briefcase (Professional) in the menu bar. Open Dashboard for full reports. Closing the dashboard keeps tracking active. Quit from the menu to stop entirely. Configure launch at login in Settings.

To try a synthetic preview without recording real app usage, run `open -a Chrona --args --preview` while Chrona is closed. The preview uses a temporary database. Quit and launch normally to start tracking.

## New in 2.3

Explore ten visualizations in [Atlas](docs/STUDIO.md), including an app galaxy, a transition flow and a day replay. See return times and focus patterns in Intelligence. Try a change in your routine, review subscriptions or revisit earlier activity in Personal lab and Memories. Customize dashboards, run focus timers and export share cards. Mac & code adds optional local editor and hardware context. Records makes individual sessions searchable.

[Native iPhone and Watch companions](Companions/README.md) build separately from source. The public download is for macOS. Save a mobile summary in Reports to transfer selected daily aggregates. Mobile signing, Apple Handoff and physical pairing require additional setup.

## What you can do

- Compare days, weeks, months, years, custom date ranges and all recorded history. Explore activity by hour, annual calendar, category, tag, app, project and focus group.
- Follow an **Application Journey** from first to last recorded use. Inspect active days, typical visits, gaps and return dates. It measures activity since logging began, not installation dates.
- Open **Weekend Analysis** to see totals, shares, app mix and averages per active day. Change workdays in Settings. Days with no recorded activity are excluded from averages.
- Use the timeline to edit an original session, assign a project or erase a time range. An edit from a clipped date view opens the full original session. Deleting an interval removes every overlapping portion.
- Set daily, weekly or monthly goals and limits. Enable reminders or weekly recaps if wanted. Focus blocks group uninterrupted sessions in the same app or a shared focus group. These are estimates.
- Export filtered sessions as CSV or JSON with UTC timestamps and milliseconds, or save a PDF summary of time by app. Masking defaults to on. CSV and JSON retain session timestamps and can include project names and domains if masking is turned off.
- Back up history, app rules, projects, goals, workdays and focus threshold in Settings → Data. A password encrypts the backup. Without one, the file is plain JSON. Restore replaces these records and switches off MCP. Clearing history removes recorded sessions and Professional task entries and keeps rules, exclusions, goals and preferences.
- Use Shortcuts, the launch widget or an [opt-in local MCP client](docs/MCP.md).

## Explore your history

[Work Patterns](docs/patterns.png) shows 28 completed days of hourly usage, focus peaks and rapid returns, with a baseline from matching weekdays. Review the last completed week or select an earlier one. In Time Machine, compare two windows of 1, 7, 14 or 30 days and swap them. Chrona Wrapped lets you revisit a year in four chapters. All views use recorded history on this Mac.

Settings → Review flags unusual intervals for manual inspection. The [review queue](docs/review.png) separates pending and reviewed sessions. Filter by app or reason, sort by duration, and open a row to inspect the timing. The checkmark records your decision locally without changing usage. Reopen a row under Reviewed. Editing an interval resets its review status. Review decisions are excluded from exports, backups, sync and MCP. Under Privacy, optionally allow extra reading time or use the foreground process’s audio state to estimate playback and possible calls on macOS 14.2+. Silent playback or audio handled by other processes can be missed. These options are off by default. In General, measure process memory, CPU and daily query latency on demand.

Under Settings → Storage, move completed sessions into a Privacy Vault, create encrypted daily backups or compare the last 30 days across Macs using a shared folder. Simultaneous time across Macs counts once in each mode’s ranking. Remote sessions stay out of local history and MCP. Read the [storage and recovery guide](docs/STORAGE.md) before moving sessions.

## Privacy and measurement

If you find a security or privacy issue, [report it privately](SECURITY.md).
Please keep personal activity data out of public issues.

Chrona uses workspace events and time since the last input. It never captures keystrokes, screenshots, audio, window titles or full URLs. It registers running apps locally, tracks one foreground app and excludes its own process. Pausing or excluding an app prevents new tracked intervals. Existing records stay until deleted. A lock, display sleep, Mac sleep or user switch stops collection. After three minutes without input the session is trimmed to the last interaction. Extend that timeout for reading, video or calls. After wake, tracking waits for fresh input. A periodic checkpoint stores time confirmed by input or the optional playback signal. An unexpected exit can lose the interval since the last checkpoint. Passive attention cannot be identified reliably.

The SQLite databases live under `~/Library/Application Support/Chrona/`. Personal uses `history.sqlite` and Professional uses `Professional/history.sqlite`. Both belong to the same macOS user and store active data unencrypted. The optional Touch ID/password prompt protects the dashboard interface. Keep exports private. The program works offline. Update checks are optional and contact GitHub. No telemetry is sent.

Optional integrations are disabled until requested. Active-domain tracking uses Automation for normal windows of Chrome, Edge and Brave. It samples about every five seconds while the browser is active, reads the tab URL in memory and stores only the host. The experimental [Safari and Firefox integration](docs/BROWSERS.md) uses a paired extension with separate setup and signing requirements. The [Professional timer buttons](docs/BROWSERS.md#professional-timer) need a separate pairing and can run without domain tracking. IDE matching uses Accessibility to compare document folders and focused window titles to local project rules. Calendar events are shown on demand in the daily timeline. MCP clients can share results with their providers.

## Build and test

Use Xcode 26.3 or a compatible newer toolchain and Node 20+ for the extension smoke test. Open `Chrona.xcodeproj` or run from the repository root.

```sh
swift test
scripts/smoke.sh
scripts/check-modes.sh
# Optional with iOS and watchOS SDKs
scripts/check-companions.sh
UNIVERSAL=1 scripts/package.sh 2.6.0
scripts/verify-release.sh 2.6.0
open dist/.build.noindex/Chrona.app --args --preview
```

For a runtime smoke test on an Apple Silicon Mac with Rosetta, use `python3 scripts/test-runtime.py dist/.build.noindex/Chrona.app`. Append `arm64` or `x86_64` to select one architecture. The script opens synthetic previews for Personal, Professional and both using a temporary home, checks the packaged MCP handshake and reports memory snapshots. It requires a graphical session.

To compare the menu snapshot and full report on 5,000 synthetic intervals, run `CHRONA_BENCHMARK=1 swift test -c release --filter menuBenchmark`.

To benchmark previous-period comparisons, run `CHRONA_BENCHMARK=1 swift test -c release --filter comparisonBenchmark`. This creates a temporary database with 182,500 fictional sessions, checks totals against the original implementation, and prints median timings for five warm runs. Set `CHRONA_MILLION=1` alongside `CHRONA_BENCHMARK=1` to exercise 2,000 days with one million sessions.

The Xcode project is checked in. When targets or source paths change, regenerate it from `project.yml` using XcodeGen 2.49.1. The Swift package provides the core tests and standalone MCP executable. The complete distribution includes widget, intents and helper via the Xcode build script.

## Release process

Push changes to main, then push a version tag such as `v2.6.0` pointing to that commit. Pull requests and pushes to main run tests and build a downloadable Actions artifact. A tag push also checks that the tagged commit is reachable from main, rebuilds the universal binaries and publishes the DMG, ZIP and checksums to GitHub Releases. Other branches cannot publish through the normal release path.

To check a downloaded release without launching the app, place both archives and SHA256SUMS in one directory and run `scripts/verify-release.sh 2.6.0 /path/to/downloads` on macOS. The script checks the manifest, mounts the disk image read-only, verifies both app bundles, and compares the universal app, widget, Safari extension and MCP helper byte for byte.

Local maintainers with Developer ID can set `SIGN_IDENTITY` and an existing Keychain `NOTARY_PROFILE` to notarize and staple the app before packaging both archives, then notarize and staple the disk image. Public CI uses ad hoc signing. Automatic installation is unavailable in ad hoc builds. On eligible Developer ID builds you can enable installation on quit. Chrona checks the GitHub release version, origin, size and digest, requires the matching app identifier and Developer ID team, verifies the code and notarization, and checks Gatekeeper approval. It rechecks signatures before an atomic swap in a writable installation directory and keeps the previous bundle for rollback. Never commit certificates, personal databases or credentials.

## Contributing

Issues and patches are welcome. Test with fictional histories, explain any new permissions and preserve offline defaults. See the [MIT license](LICENSE).
