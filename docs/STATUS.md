# Implementation ledger

## First public preview (0.1.0)

- Native Swift app, Xcode project, Swift package and GRDB storage. Workspace activation, running-app inventory, pause, global shortcut, exclusions, idle trimming, sleep, lock, user-switch signals, checkpoints and launch at login.
- Interactive dashboard in English and Brazilian Portuguese, date or app/category/tag filters, period comparisons, timeline editing, annual calendar, hourly activity, treemap, session histogram, transition flow and stacked hourly category bars, categorization and optional Finder tag import.
- Application Journey and Weekend Analysis share the same reporting code with the opt-in local MCP server. Stdio only, read-only, no daemon. See MCP.md.
- Projects, rates, goals and limits, optional notifications, break reminders and weekly recap. CSV, PDF, JSON, retention, authentication prompt and optional password-protected backup.
- Optional domain sampling in Chrome, Brave and Edge, project-name matching in supported IDEs, Calendar on demand, widget deep links and App Intents. Optional daily GitHub release check. Installation of updates is manual.
- Release workflow tests main and publishes universal DMG, ZIP and SHA-256 manifest for vMAJOR.MINOR.PATCH on its history.

## Verification and remaining work

Run swift test and scripts/smoke.sh, then UNIVERSAL=1 scripts/package.sh. Use --preview for synthetic UI checks. The tests cover session transitions, idle gaps, day boundaries, daylight saving, focus, journey, workday averages, consent and revocation, backup, interval removal and checkpoint reopening.

Next validation should exercise actual lock/unlock, sleep, fast switching, long unattended runs, battery, RAM and CPU with Instruments. Check VoiceOver, translations and older Macs, widget registration, Shortcuts, login items, Touch ID, Calendar, Automation and Accessibility on signed installations. No performance targets have been certified. Test optional integrations with explicit permission and fictional data only.

Open product work includes safe automated update installation and Developer ID notarization, private-window-safe Safari and Firefox integrations, file/workspace-specific IDE integrations beyond title matching, media-aware inactivity, richer timeline grouping and zoom. Benchmark indexed raw sessions at multi-year scale before adding materialized summaries. Large reports and restore operations may need further memory and latency tuning. Follow the separate backlog in PLAN.md for later ideas.
