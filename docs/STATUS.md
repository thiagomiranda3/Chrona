# Implementation ledger

## In development

Application profiles show active time, share, session statistics, hourly peaks and direct transitions within the selected report. Open them from Applications or the overview context menu. App, tag and category filters now match only their own field. Added coverage for midnight, gaps, interval clipping and ambiguous filter names. Checked narrow dark pt-BR and standard light English synthetic previews.

The sliders beside Overview open a persistent section editor. The chart supports range selection and keyboard navigation, with calendar-aligned partial months. Gaps between hourly groups are visible in the timeline. A 23-test run covers calendar alignment and forward and reverse selection. Visually checked the default and reordered layouts with fictional data. Verify pointer and VoiceOver behavior on a physical Mac.

Next, reduce comparison query cost for long ranges and verify it against the previous in-memory reference.

## 0.2.1

Period comparisons include categories present on either side, with dates, totals and a shared bar scale. The preview with a 960-point-wide window confirmed a drop to zero in Portuguese. The previous period remains a summary without raw sessions.

## 0.2.0

Dashboard and menu redesigned with shared colors, icons, adaptive charts, localized date controls, English and pt-BR, light and dark themes. The timeline supports interval drill-down, navigation, zoom and collapsible hourly groups. The searchable app list includes rules for unused apps. Settings now have separate tabs. Closing the dashboard releases its state. Comparisons use lightweight totals. See CHANGELOG.md.

Verified locally with 19 Swift tests, the MCP integration suite, synthetic UI previews at standard and narrow sizes, and a universal Xcode package. Recheck keyboard accessibility, translations and long-run power use on real hardware. Preserve existing app identity and database during upgrades.

## First public preview (0.1.x)

- Native Swift app, Xcode project, Swift package and GRDB storage. Workspace activation, running-app inventory, pause, global shortcut, exclusions, idle trimming, sleep, lock, user-switch signals, checkpoints and launch at login.
- Interactive dashboard in English and Brazilian Portuguese, date or app/category/tag filters, period comparisons, timeline editing, annual calendar, hourly activity, treemap, session histogram, transition flow and stacked hourly category bars, categorization and optional Finder tag import.
- Application Journey and Weekend Analysis share the same reporting code with the opt-in local MCP server. Stdio only, read-only, no daemon. See MCP.md.
- Projects, rates, goals and limits, optional notifications, break reminders and weekly recap. CSV, PDF, JSON, retention, authentication prompt and optional password-protected backup.
- Optional domain sampling in Chrome, Brave and Edge, project-name matching in supported IDEs, Calendar on demand, widget deep links and App Intents. Optional daily GitHub release check. Installation of updates is manual.
- Release workflow tests main and publishes universal DMG, ZIP and SHA-256 manifest for vMAJOR.MINOR.PATCH on its history.

## Verification and remaining work

Run swift test and scripts/smoke.sh, then UNIVERSAL=1 scripts/package.sh. Use --preview for synthetic UI checks. The tests cover session transitions, idle gaps, day boundaries, daylight saving, focus, journey, workday averages, consent and revocation, backup, interval removal and checkpoint reopening.

Next validation should exercise actual lock/unlock, sleep, fast switching, long unattended runs, battery, RAM and CPU with Instruments. Check VoiceOver, translations and older Macs, widget registration, Shortcuts, login items, Touch ID, Calendar, Automation and Accessibility on signed installations. No performance targets have been certified. Test optional integrations with explicit permission and fictional data only.

Open product work includes safe automated update installation and Developer ID notarization, private-window-safe Safari and Firefox integrations, file/workspace-specific IDE integrations beyond title matching, media-aware inactivity. Benchmark indexed raw sessions at multi-year scale before adding materialized summaries. Large reports and restore operations may need further memory and latency tuning. Follow the separate backlog in PLAN.md for later ideas.
