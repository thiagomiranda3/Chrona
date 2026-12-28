# Chrona product plan

Chrona is a free, public, open-source macOS app for understanding where time goes. No paid tier, advertising, telemetry, accounts or monetization. English and Brazilian Portuguese. macOS 14+, native Swift 6, SwiftUI, AppKit, Swift Charts, SQLite via GRDB. Keep the product useful offline. Use this document as the initial scope and STATUS.md as the implementation ledger.

## Milestones and acceptance criteria

1. **Collection.** Menu bar only at startup, optional login item, no dock icon. Observe application activations instead of scanning processes. One eligible foreground app at a time, even across Spaces and monitors. Close sessions on switch, termination, pause, lock, sleep and user change. Three-minute retroactive idle cutoff with per-app overrides. Exclude apps, resume on interaction, checkpoint against crashes. Never infer activity through downtime. Default to no input capture, titles, URLs, screenshots, audio or network. Optional longer tolerances for reading, calls and video. Store raw intervals, derive summaries, respect time zones and daylight saving.
2. **Dashboard.** Native light/dark popover with current session, today's total, trend, ranking and quick pause. Day, week, month, year, lifetime, rolling and custom ranges, comparisons, hourly distribution, trends, top apps, categories and per-app statistics. Select a segment to explore it. Develop bar, area, donut, calendar heatmap, histogram, transition flow and treemap views.
3. **Organization.** Manual choice > macOS category > Spotlight category > known apps and local hints > Other Apps for review. Optional Finder tags, editable category, color, multiple tags and productivity group. Timeline with grouping, zoom, day navigation, breaks and private interval deletion, corrections and project assignment. Data portability via CSV and JSON. **Application Journey** must expose first and last recorded use, active days, gaps and return to use per app. **Weekend Analysis** compares weekday and weekend totals, normalized daily averages and app mix. **Local MCP Server** exposes opt-in read-only aggregates to a user-selected client over stdio. These three are current scope.
4. **Focus and reporting.** User-defined related app groups, focus blocks, context switches, interruptions, short visits, return patterns, peak hours and period trends. Daily/weekly/monthly goals, limits, optional reminders, configurable workdays and hours. Weekly recaps, local statistical insights, PDF reports. Avoid presenting inferred attention as measured productivity.
5. **Projects and integrations.** Manual project/client switch, retrospective assignment, rates and estimated billable value. Opt-in integrations for editor workspaces, browser active domains (exclude private mode, background tabs and duplicate time), Calendar, widgets, Shortcuts and App Intents. Keep sensitive collection disabled unless explicitly enabled. Assess permissions per integration.
6. **Distribution and quality.** Onboarding, localization, accessibility, configurable retention, Touch ID dashboard protection, backup/restore, long-run tests, Instruments, signing, notarization, DMG, update support. GitHub Actions must test main and publish downloadable binaries and checksums for version tags on main. Keep Developer ID credentials out of source. Track CPU <0.1% mean in background, memory <30 MB idle / <100 MB with dashboard, menu <100 ms and daily queries <50 ms as measurement goals, not promises.

## Path to 1.0

The sequence below is a working plan. Ship tested improvements in small releases and revise priorities using issues and measurements.

- **0.3 · Explore usage.** Make the overview configurable. Open app profiles, inspect switches, select intervals with a pointer or keyboard, and verify both languages in narrow windows.
- **0.4 · Understand patterns.** Explain peaks, short interruptions, workday differences and trends using the actual dates and sample sizes. Label incomplete periods and avoid claiming to measure intent.
- **0.5 · Accuracy and efficiency.** Exercise idle recovery, sleep, lock, fast switching, DST and crash recovery. Profile multi-year synthetic histories, dashboard latency, menu memory and background power on hardware.
- **0.6 · Optional integrations.** Test authorization, revocation, redaction and offline behavior for MCP, widgets, Calendar, IDE and browser support. Keep integrations off by default. Defer browsers with unreliable private-window detection.
- **0.7 onward · Distribution and accessibility.** Test first launch, upgrades, backup recovery, keyboard navigation, VoiceOver, contrast, localization and compatibility across supported macOS versions. Document release verification, signing and notarization status.
- **1.0 · Stable use.** Verify release artifacts on both architectures. Review unresolved data loss, privacy, tracking accuracy and upgrade issues before promoting a release candidate. Record measured results and gaps in STATUS.md. Keep maintaining performance, privacy, accessibility and compatibility after 1.0.

## Approved roadmap through 2.0

These are development milestones. Release tags require tested deliverables. Keep native macOS 14 support and the app free and local by default. Never enroll users in integrations, uploads or background sync on upgrade.

- **1.2 · Everyday interface.** Give the quick menu live, privacy-aware totals and a direct session shortcut. Compare partial intervals and app deltas. Resize the activity chart and breakdown independently, retain the layout, respect Reduce Motion and keep keyboard controls.
- **1.3 · Local intelligence.** Rank sustained focus hours, quantify rapid returns and potential distractions, show historical baselines with sample size and generate weekly summaries automatically on device. Describe observations without inferring intent.
- **1.4 · Tracking accuracy.** Opt-in foreground media, meeting and reading support, workspace assignment, private-safe Safari and Firefox integration, and a review queue for uncertain intervals. Exclusions, pause and lock always win.
- **1.5 · Reliability.** Add opt-in automatic updates with authenticated code verification, encrypted scheduled backups, diagnostics and power-aware scheduling. Support Developer ID signing and notarization without storing credentials in source. Record missing external approvals separately.
- **2.0 · Personal history.** Deliver Chrona Wrapped, Time Machine period exploration, Work Patterns, a local encrypted Privacy Vault and optional encrypted multi-Mac sync. Prevent overlapping histories from silently inflating time. Test migrations, consent withdrawal, duplicate input, failure recovery and both languages. Verify the public release downloads.

## Backlog

- [x] **Expand automatic app categorization.** Aim to classify nearly every Mac app, including apps already marked as Uncategorized. Expand the local catalog of bundle identifiers and app families. Build on the existing `LSApplicationCategoryType` lookup and use other reliable category metadata available from macOS when present. Preserve manual choices and rules independently in Personal and Professional. Allow manual choices for unresolved apps directly in the review list. Keep ambiguous evidence out of automatic matches. Measure coverage before and after by unique app count and share of tracked time, and test apps with and without macOS metadata.

## Later ideas only

Smart Reminders, grouping app versions, general CLI, Git activity correlation and automation rules remain deferred.

## Release verification for 2.0

The roadmap tracks implementation by milestone with one combined 2.0.0 release. Verification includes scripted Swift and browser tests, synthetic preview review, archive comparisons and the four universal executables. Keep real-device evidence separate from simulated tests. Developer ID distribution, notarization and the signed upgrade path require external signing credentials. Permanent Firefox installation and real Safari extension verification have separate prerequisites documented in BROWSERS.md.

The combined 2.0.0 release shipped on December 26, 2026. See [STATUS.md](STATUS.md) for public artifact checks, benchmarks and remaining device and signing checks. Keep later ideas in the backlog until requested.

## Approved direction after 2.0 · Personal and Professional

Chrona remains a free MIT app. Personal stays the default on upgrade. First launch offers Personal, Professional or both. Choosing the visible dashboard must never change collection. Use one macOS event source and independent sessions, privacy, consent, preferences and storage. Never aggregate modes, automatically import personal history into professional records, or upload data by default.

Milestones 2.1 and 2.2 shipped together in [2.2.0](https://github.com/thiagomiranda3/Chrona/releases/tag/v2.2.0). The 2.3 release combines the Personal milestone with the additional Studio work below. Version 2.4.0 includes extended categorization, daily review, local questions and the Professional planning and billing features described in [STATUS.md](STATUS.md). The later milestones below remain planning targets.

- **2.1 · Isolation.** Preserve the original Personal database and defaults in place. Create Professional only on opt-in. Scope backup, vault, shared-folder sync, MCP, goals and schedule per mode. Verify independent pause, disable, restore and deletion.
- **2.2 · Experience.** Onboarding, reversible settings, independent windows, menu navigation, clear status, controls for one or both, optional separate icons. Preserve legacy projects for explicit access. Keep business tools out of the everyday Personal interface.
- **2.3 · Personal.** Focus sessions, breaks, optional well-being checks, habits, late-night usage, changes in routine and work/life trends. Personal dashboards and recurring reports.
- **2.4–2.6 · Professional.** Task timers, offline entries and a separate work ledger. Projects, clients, priorities, subtasks, timesheets, planning, recurrence, calendar reconciliation, estimates, budgets, rates, billing, invoices, expenses and margins. A task hour overlapping an app hour is never two hours of work.
- **2.7–2.8 · Intelligence and integrations.** Explainable local suggestions, daily review, natural language queries, personalized dashboards, reports, Shortcuts and optional connectors. Require specific grants for external actions.
- **2.9–3.0 · Expansion and verification.** Separate professional workspaces, optional cross-device editing and approval-based team sharing. Review access, data portability, migrations, accessibility, performance and distribution. External payment or collaboration services need a distinct opt-in. Test memory goals under 25 MB Personal, 30 MB Professional and 40 MB together in background. Record evidence and gaps in STATUS.md.

## Approved expansion after 2.2

Build a shared local intelligence layer scoped to the selected history. Deliver behavioral associations and recovery, ten visual explorations, life history and milestones, subscription economics, self-experiments, forecasts, optional achievements, developer and Mac context, personalization, selective privacy, widgets and companion clients. Keep the app free, native and offline. Never infer a medical condition or causation. Prefer time-based goals and rest over long working hours. Never read source bodies or capture keystrokes. Opt-in integrations and optional external device transport require separate consent. Keep local commits until verification, then push main and publish one tested version. Track real device and signing gaps separately.
