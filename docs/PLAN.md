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

Follow the [desktop queue](DESKTOP.md) alongside this roadmap. The current scope is macOS only. Companion devices are deferred. Keep integrations opt-in, maintain separate histories and verify feature behavior with isolated data.

- [x] **Expand automatic app categorization.** Aim to classify nearly every Mac app, including apps already marked as Uncategorized. Expand the local catalog of bundle identifiers and app families. Build on the existing `LSApplicationCategoryType` lookup and use other reliable category metadata available from macOS when present. Preserve manual choices and rules independently in Personal and Professional. Allow manual choices for unresolved apps directly in the review list. Keep ambiguous evidence out of automatic matches. Measure coverage before and after by unique app count and share of tracked time, and test apps with and without macOS metadata.

### Personal after 2.4.0

These are proposed priorities for Personal alongside the shared roadmap below. Version numbers are planning targets. Start with the ideal day, custom habits and time budgets. Build on the [existing Personal tools](STUDIO.md) and [2.4.0 features](STATUS.md).

Keep every feature free, open source and useful offline. Use only the selected Personal history, respect exclusions and private hours, and request separate consent for optional integrations. Prefer existing records over extra background collection. Support English and Brazilian Portuguese, keyboard navigation and VoiceOver throughout.

#### 2.5.0 · Personal habits, goals and time budgets

- [x] **Ideal day.** Let people plan blocks for their day and compare planned and recorded time side by side. Show gaps where there is no record.
- [x] **Custom habits.** Support manual check-ins for activities away from the Mac, including reading, exercise, study and personal projects.
- [x] **Time budgets.** Allocate available time across study, work, entertainment and other chosen areas. Show time used and remaining per area.
- [x] **Flexible goals.** Extend goals and limits with separate workday and weekend targets.
- [x] **Consistency.** Show streaks and weekly completion rates. Allow planned rest days without breaking a streak or counting a completion.
- [x] **Challenges.** Extend the weekly challenge to offer 7, 14, 30 and 90-day options.
- [x] **Long-term goals.** Show time accumulated and remaining toward a personal target.

#### 2.6.0 · Personalized insights and local questions

- [x] **Best focus hours.** Rank time windows by sustained focus blocks on comparable days. Show the number of days behind each estimate.
- [x] **Routine changes.** Highlight meaningful shifts in app use, categories and daily schedules across several weeks.
- [x] **End-of-day forecast.** Estimate total Mac time by the end of today from elapsed use and similar days. Show uncertainty when data is sparse.
- [x] **Adaptive suggestions.** Use local feedback on accepted, dismissed and ignored suggestions to adjust their relevance and frequency.
- [x] **Ask Chrona.** Support comparisons across periods and categories, including “Am I using social media more than three months ago?”
- [x] **Habit patterns.** Explore associations between habits, time of day and interruptions. Explain the evidence and avoid causal claims.

#### 2.7.0 · Digital well-being and balance

- [x] **Repeated checking.** Highlight short cycles of reopening the same apps. Show observable activity without inferring intent or diagnosing behavior.
- [x] **Smart breaks.** Suggest a pause based on continuous use and breaks already taken.
- [x] **Evening wind-down.** Show usage near a bedtime chosen by the user.
- [x] **Rest mode.** Offer optional reminders to wrap up Mac use at a chosen time.
- [x] **Time quality.** Let people rate whether a period felt well spent and revisit those ratings in Daily review.

#### 2.8.0 · Visualizations and retrospectives

**New views**

- [x] **24-hour clock.** Show daily activity on a circular timeline.
- [x] **Habit calendar.** Show daily consistency, missed check-ins and planned rest days.
- [x] **Balance radar.** Compare time allocated to different areas of life.
- [x] **Digital life timeline.** Expand Memories to trace changes in interests and habits across years.
- [x] **Ideal versus actual.** Turn the daily plan comparison into an aligned visual timeline.
- [x] **Distraction map.** Show hours, apps and transition sequences associated with interruptions.
- [x] **Focus calendar.** Identify days and hours with the longest sustained sessions.

**Chrona Wrapped**

- [x] Offer weekly, monthly, quarterly and annual retrospectives.
- [x] Highlight apps entering or leaving the routine and changes in interests.
- [x] Include personal records and progress or setbacks against chosen habits.
- [x] Compare with the same period a year earlier, noting gaps in coverage.
- [x] Show changes in the balance between work and leisure using Personal categories.
- [x] Extend share cards to retrospectives with private details hidden by default and a preview before export.

#### 2.9.0 · Categorization, integrations and widgets

- [x] **Category hierarchy.** Support parent categories, subcategories and totals without double counting.
- [x] **App families.** Group editions and versions of the same app in reports while preserving individual rules.
- [x] **Website categories.** Categorize sites by domain only with browser access enabled.
- [x] **New apps.** Identify recently installed apps and offer a category review. Distinguish installation dates from first recorded use.
- [x] **Local learning.** Extend suggestions from manual corrections to more related apps, preserving explicit choices and macOS metadata priority.
- [x] **Confidence.** Explain each suggestion’s source and confidence. Leave ambiguous matches open for review.
- [x] **Coverage.** Periodically revisit unresolved apps and show changes in coverage by app count and recorded time.
- [x] **Different uses of one app.** Allow study and entertainment within the same app, such as YouTube, using manual labels or explicitly authorized context.
- [ ] **Live summary widget.** Offer a daily Personal summary with explicit consent. Stop sharing and clear the summary on revocation. Implemented for signed App Group builds. Keep open for end-to-end validation with a signing team.

#### 3.0.0 · Experience, performance and stability

- [x] **Menu bar.** Let users choose visible metrics and quick actions.
- [x] **Floating panel.** Make the compact panel’s contents and layout configurable.
- [x] **Responsive layouts.** Refine compact windows and make better use of large displays.
- [x] **Resource use.** Dashboard queries now skip unrelated data and prefilter sessions. Compare sustained CPU and memory with targets in the menu and dashboard.
- [x] **Battery saver.** Adaptive polling now responds to battery, thermal and power conditions. Verify collection accuracy and unplugged energy use on hardware.
- [x] **Storage diagnostics.** Show database size, growth over time and the effect of retention settings.
- [ ] **Accessibility.** Verify complete keyboard navigation, visible focus, VoiceOver reading order and accessible alternatives for charts.
- [x] **Stability.** Exercise upgrades, recovery, long histories, sleep and wake with temporary stores before release.

### Personal after 3.0

These proposed milestones extend the earlier Personal backlog. Keep basic time tracking lightweight. Load advanced modules only when used, require explicit consent for integrations and keep Personal data separate from Professional. Reserve entire releases for performance, bug fixes and usability improvements when needed.

#### 3.1 · Digital memory and personal journal

- [x] Draft an editable daily journal from recorded activity, clearly marking gaps.
- [x] Attach personal notes to time ranges on the timeline.
- [x] Search past events across notes and activity. For “When did I start learning Swift?”, show the earliest supporting records and their dates.
- [x] Create digital time capsules to revisit on a chosen date.
- [x] Compare user-defined phases of life using the same measures.
- [x] Record personal milestones alongside the automatic milestones in Memories.
- [x] Highlight interests that faded and later returned, with a way to correct the interpretation.

#### 3.2 · Life planning

- [x] Extend the ideal day into a weekly schedule of time blocks.
- [x] Break quarterly and annual goals into smaller milestones.
- [x] Maintain a list of things to learn and schedule practice sessions.
- [x] Track hobbies across manual check-ins and related app activity.
- [x] Connect selected Apple Reminders lists with explicit permission.
- [x] Plan vacations and rest periods that pause scheduled goals and reminders.
- [x] Estimate completion dates for personal goals using remaining effort and recent pace.
- [x] Automatically prepare an end-of-week review comparing plans with recorded progress.

#### 3.3 · On-device intelligence

Offer optional processing on compatible Macs. Keep existing local queries available without a model. Let users inspect the records behind generated answers.

- [x] Extend Ask Chrona with conversational follow-up questions across retained Personal history.
- [x] Generate narrative reports tailored to the user's selected goals and interests.
- [x] Identify recurring sequences of activities spanning several apps or days.
- [x] Suggest goals for review before adding them.
- [x] Use authorized context to suggest activity labels while preserving manual choices.
- [x] Explain observed changes in routines with supporting comparisons and uncertainty.
- [x] Draft a weekly plan from priorities, available time and past routines for the user to edit.

#### 3.4 · Mac organization and app inventory

- [x] Offer a local inventory of installed applications.
- [x] Identify installed apps with no usage in the retained history and show the observation period.
- [x] Group apps with similar functions for comparison.
- [x] Record installations and updates observed after inventory tracking is enabled.
- [x] Compare disk space occupied with frequency of use.
- [x] Suggest rarely used apps for manual review. Leave uninstall decisions to the user.
- [x] Show shifts in usage from one tool to another over time.
- [x] Connect inventory entries to cumulative software costs in Personal lab.

#### 3.5 · Automation and rules

Let people enable, test and disable individual rules. Respect pauses, exclusions and private hours. Require permission for external actions.

- [x] Start a focus session when a chosen app such as Xcode opens.
- [x] Suggest a break after a configurable amount of time in a category, such as 30 minutes on social media.
- [x] Switch dashboard layouts when an external display connects.
- [x] Run a selected Apple Shortcut when a goal is reached.
- [x] Silence reminders during meetings and restore them afterwards.
- [x] Generate a local report on a recurring schedule, such as every Friday.

#### 3.6 · Advanced personalization

- [x] Extend the overview editor with free placement of dashboard components.
- [x] Resize components independently.
- [x] Browse and preview a theme library.
- [x] Import and export layouts without including activity history.
- [x] Schedule theme changes by time of day.
- [x] Create profiles for study, work, leisure and travel within Personal.
- [x] Customize chart appearance and displayed measures.
- [x] Choose alternative app and menu bar icons.

#### 3.7 · Personal technology costs

- [x] Summarize annual costs across software purchases and subscriptions.
- [x] Estimate Mac cost per recorded hour using a user-entered purchase price.
- [x] Track spending on equipment and upgrades.
- [x] Extend app cost comparisons with the user's own assessment of usefulness.
- [x] Simulate reducing selected subscriptions and show potential savings.
- [x] Project technology expenses over several years with editable assumptions.
- [x] Keep a dated history of user-entered price changes so past totals retain their original rates.

#### 3.8 · Apple ecosystem

- [ ] Expand the iPhone companion with history browsing and personal planning.
- [ ] Design an interactive, expanded iPad dashboard.
- [ ] Add Apple Watch habit check-ins, breaks and quick controls.
- [ ] Offer private retrospectives and dashboards on Apple TV with user-controlled visibility.
- [ ] Explore spatial history visualizations on Vision Pro.
- [x] Extend Siri support to spoken queries and commands.
- [x] Let users choose which Chrona information is searchable in Spotlight.
- [x] Offer optional encrypted iCloud synchronization with clear conflict handling and consent withdrawal.

#### 3.9 · Extensibility and integrations

- [x] Document a local API with explicit access scopes.
- [x] Provide a general command-line interface.
- [x] Design an extension system with permissions users can inspect and revoke.
- [x] Support advanced queries over the user's own data.
- [x] Offer optional export of selected notes and summaries to Obsidian.
- [x] Integrate selected queries and actions with Raycast.
- [x] Export structured datasets with documented fields for analysis tools.
- [x] Create a community library of reusable dashboard and report templates with no personal history attached.

#### 4.0 · Privacy, data ownership and consolidation

- [x] Offer full database encryption with a tested migration and recovery process.
- [x] Configure automatic deletion by app or category and preview affected records.
- [x] Set retention periods independently for each type of information.
- [x] Let users review when integrations accessed data and which permissions they used.
- [x] Extend the privacy audit into a central panel for reviewing and revoking permissions.
- [x] Export all personal records in documented open formats and verify completeness.
- [x] Explore a portable mode with a user-selected storage location.
- [x] Guide migration between Macs and verify the transferred data before switching stores.

## Additional desktop workflows

- [x] Compare Git timestamps and editor activity by workspace and local day.
- [x] Configure general-purpose smart reminders.

## Release verification for 2.0

The roadmap tracks implementation by milestone with one combined 2.0.0 release. Verification includes scripted Swift and browser tests, synthetic preview review, archive comparisons and the four universal executables. Keep real-device evidence separate from simulated tests. Developer ID distribution, notarization and the signed upgrade path require external signing credentials. Permanent Firefox installation and real Safari extension verification have separate prerequisites documented in BROWSERS.md.

The combined 2.0.0 release shipped on December 26, 2026. See [STATUS.md](STATUS.md) for public artifact checks, benchmarks and remaining device and signing checks. Keep later ideas in the backlog until requested.

## Approved direction after 2.0 · Personal and Professional

Chrona remains a free MIT app. Personal stays the default on upgrade. First launch offers Personal, Professional or both. Choosing the visible dashboard must never change collection. Use one macOS event source and independent sessions, privacy, consent, preferences and storage. Never aggregate modes, automatically import personal history into professional records, or upload data by default.

Milestones 2.1 and 2.2 shipped together in [2.2.0](https://github.com/thiagomiranda3/Chrona/releases/tag/v2.2.0). The 2.3 release combines the Personal milestone with the additional Studio work below. Version 2.4.0 includes extended categorization, daily review, local questions and the Professional planning and billing features described in [STATUS.md](STATUS.md). Version 2.5.0 combines the Mac changes listed in the [changelog](../CHANGELOG.md#250). Version [2.6.0](../CHANGELOG.md#260) adds Windows executable grouping, optional controller activity and faster suggested hours on Mac. Subsequent milestone numbers remain planning targets.

- **2.1 · Isolation.** Preserve the original Personal database and defaults in place. Create Professional only on opt-in. Scope backup, vault, shared-folder sync, MCP, goals and schedule per mode. Verify independent pause, disable, restore and deletion.
- **2.2 · Experience.** Onboarding, reversible settings, independent windows, menu navigation, clear status, controls for one or both, optional separate icons. Preserve legacy projects for explicit access. Keep business tools out of the everyday Personal interface.
- **2.3 · Personal.** Focus sessions, breaks, optional well-being checks, habits, late-night usage, changes in routine and work/life trends. Personal dashboards and recurring reports.
- **2.4–2.6 · Professional.** Task timers, offline entries and a separate work ledger. Projects, clients, priorities, subtasks, timesheets, planning, recurrence, calendar reconciliation, estimates, budgets, rates, billing, invoices, expenses and margins. A task hour overlapping an app hour is never two hours of work.
- **2.7–2.8 · Intelligence and integrations.** Explainable local suggestions, daily review, natural language queries, personalized dashboards, reports, Shortcuts and optional connectors. Require specific grants for external actions.
- **2.9–3.0 · Expansion and verification.** Separate professional workspaces, optional cross-device editing and approval-based team sharing. Review access, data portability, migrations, accessibility, performance and distribution. External payment or collaboration services need a distinct opt-in. Test memory goals under 25 MB Personal, 30 MB Professional and 40 MB together in background. Record evidence and gaps in STATUS.md.

## Approved expansion after 2.2

Build a shared local intelligence layer scoped to the selected history. Deliver behavioral associations and recovery, ten visual explorations, life history and milestones, subscription economics, self-experiments, forecasts, optional achievements, developer and Mac context, personalization, selective privacy, widgets and companion clients. Keep the app free, native and offline. Never infer a medical condition or causation. Prefer time-based goals and rest over long working hours. Never read source bodies or capture keystrokes. Opt-in integrations and optional external device transport require separate consent. Keep local commits until verification, then push main and publish one tested version. Track real device and signing gaps separately.
