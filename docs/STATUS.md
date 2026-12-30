# Implementation ledger

## After 2.6.0 · Security reporting

Enabled private vulnerability reporting on GitHub and linked the
[security policy](../SECURITY.md) from the README. The policy covers
reporting with synthetic data and the signing status of the 2.6.0 downloads.
The existing release tags and packages are unchanged.

## 2.6.0 · Wine, CrossOver and controller activity on Mac

See the [changelog](../CHANGELOG.md#260) and [desktop guide](DESKTOP.md#windows-programs-on-macos). This release covers macOS. The mobile targets remain unchanged. Recurring local development is paused.

The 2.6.0 release checks passed locally. Swift reported 420 tests including seven gated skips. Smoke and mode isolation checks passed. The universal package passed disk image, ZIP, SHA-256, signature, version and binary equality checks. The menu, dashboard and MCP helper ran against synthetic data on arm64 and x86_64 via Rosetta. Packages use ad hoc signatures without Apple notarization. Live CrossOver gameplay with a physical controller remains unverified.

### Memories, simulation and goal consistency

Memories maps stored aliases to one slot per visible app, then releases the DB before calendar aggregation. On this Mac, each temporary visit now occupies 24 bytes instead of 32, saving about 8 MB for a million visits before array capacity and other overhead. Legacy simulation targets resolve on lookup. New goal and simulation limit checks reject duplicates across aliases, while existing stored goals remain unchanged.

Swift reported 420 tests with seven gated skips. All four opt-in optimized benchmarks passed separately, including the million-visit run. Memories loaded in 1.41 s, with 23 balance changes in 26 ms. The filtered dashboard median was 0.210 s and the reference full read plus filtering took 2.82 s. Mode isolation, smoke, 26 keyboard checks, universal build and synthetic arm64 and x86_64 (Rosetta) startup checks passed, including the menu, dashboard and MCP helper. Xcode reported an outdated CoreSimulator during the Mac build. No mobile targets were tested.

Next desktop work should exercise legacy app targets in Personal experiments, launch rules and Professional foreground timers. Preserve the scope of explicit per-app grants. Test old and new IDs, simultaneous rules, ignored apps and private masks in isolated modes. Measure repeated app-index construction on a large synthetic app list before changing the cache. Real CrossOver gameplay and a physical gamepad remain unverified.

### Shared foreground totals

Personal practice goals, journal app search, phase comparisons and rated-day activity now resolve the same app as Applications. Selecting several old IDs for one practice counts each visit once. The local API uses the same project-independent app and category totals within existing read scopes. Tested alias filters and ignored groups using temporary stores. Swift reported 419 tests including seven gated skips. Mode and smoke checks passed.

### Personal controller activity

Added a local, default-off switch in Personal → Settings → Privacy. Only an eligible foreground app in Games can enable background controller events. The existing idle checks ask GameController for the most recent button or directional change. No raw values, device identities or extra timers are stored. The monitor stops observing on a switch away, pause, sleep, lock, mode shutdown or revocation. A keyboard timestamp cannot roll a confirmed checkpoint backward. The permission is visible in the collection audit, can be revoked and is turned off during settings transfer.

Swift reported 418 tests including seven gated skips. Synthetic controller tests cover disconnection, inactivity, focus switches, stale events, clock rollback and isolation. Mode and smoke checks passed. Verified eight keyboard focus cycles and eight accessibility inspections for the Windows list and profile, Personal privacy settings and Professional suggestions in English and Portuguese. Universal macOS build passed. Isolated arm64 menu startup was 0.24–0.25 s and dashboard readiness 0.52–0.63 s on synthetic data. No physical controller, live game or Intel runtime was exercised. A controller that macOS cannot see, or one held steady with no input changes, may still trigger idle.

### Professional suggested hours

Suggested hours now stream only the needed session columns, reuse calendar day boundaries, read only work entry intervals and compute project evidence once per app across Wine aliases. Changing period, timer or revision cancels obsolete reads. A filtered list is built once per request away from the UI. Refresh retains only unchanged selections on the visible page. Acceptance still rechecks evidence and conflicts in one transaction.

Swift reported 415 tests including seven gated skips. The optional suggestions benchmark also passed separately. On a temporary 14,000-visit history the median of five warm reads went from 86.6 ms to 43.2 ms in local debug builds. This is a diagnostic comparison, not a release performance guarantee. Covered cancellation, filter intersections, project evidence across aliases, midnight splits, stale selections, malformed dates and unused session metadata. Reviewed compact PT and EN previews.

### CrossOver and Wine executable identity

The monitor now resolves foreground executable names before consulting the app cache. Known loaders, driver probes and wrappers can share the same executable across launches. Historical grouping is computed at read time in both modes. Dashboard filters, menu totals, comparisons, local question evidence, simulations and goal history use the same projection. Personal masks follow all grouped IDs. The Applications profile explains which IDs contributed time. The native Steam app, Windows launcher and web helper retain separate foreground time. Raw archive IDs and sessions remain unchanged.

Swift reported 411 tests including six gated skips. Isolated mode checks and smoke tests passed. Used synthetic loader switches, idle transitions, private aliases, duplicate checkpoints, goals, filters and backup round trips. Reviewed compact Portuguese Applications and English profile previews. Live gaming with a controller remains unverified. Old host rows cannot distinguish multiple games that previously shared one stored name. Distinct executables with the same file name can still match across bottles. Conflicting manual settings stay separate. No release or installed app change.

## 2.5.0 · Personal insights and Professional workflows

This Mac release combines the following development notes. See the [grouped changelog](../CHANGELOG.md#250) and [desktop guide](DESKTOP.md). The separate mobile targets remain unchanged. Local checks passed for 404 Swift tests with three optional benchmarks skipped, isolated modes, smoke tests and the universal DMG and ZIP. Verified both architectures, matching binaries, signatures and SHA-256 digests. Tested the packaged menu, dashboard and MCP helper on Apple Silicon with synthetic histories. Public packages are signed ad hoc. The shared widget still requires a signed App Group build.

### Ratings and visible activity

Personal rating history can compare recorded time by category on completed days, grouped by scores of 1–2, 3 and 4–5. Only the current Personal store is queried. A bounded read returns times and visible categories, skips ignored and private apps and supports cancellation. Tests cover sparse scales, missing time versus zero category use, partial days, excluded records, cancellation and mode isolation. The initial DST fixture stopped before the transition. Moving its end to the following midnight confirmed the expected 23- and 25-hour days and morning totals. The first AX inspection exposed generic groups. Combined labels now expose the comparison as static text with all three values. Passed 404 local tests with three gated benchmarks, smoke, mode isolation, twelve keyboard cycles and twelve AX inspections in English and Portuguese. Reviewed compact layouts. Universal build passed with x86_64 and arm64 slices. Verified isolated arm64 MCP, menu and dashboard startup in both modes.

#### Desktop handoff

Recurring development paused at the user's request. The next performance task is to cancel obsolete Professional suggested-hours loads and avoid rebuilding project filters on every selection. Recheck GitHub Actions on the current main commit before release. Hosted ARM run 52356751545 could not obtain a runner. Intel run 52357438303 covers 7a86bc0 only. Full manual VoiceOver navigation, signed App Group widget testing and live integrations with authorized accounts remain open. See the desktop comparison in docs/DESKTOP.md for remaining provider checks.

### Personal rating history

Added side-by-side rating trends for equal current and prior 7, 30 and 90 day windows ending on the selected date. Each metric has an independent denominator. No written intentions or app sessions enter this calculation. Covered cleared scores, empty history, date boundaries and four separate rating periods. Passed 402 tests with three gated benchmarks, modes, smoke, ten focus cycles and ten AX checks with row labels for present and missing scores. Reviewed compact PT and EN empty and populated states, then pressed a synthetic row and verified that Daily review changed to yesterday in both languages. Universal build and isolated arm64 startup passed for this and the profile changes.

### App activity by hour and date

Profiles in both modes now open exact occurrences of a local hour, using only the clipped sessions in the current report. The background scan and sort are cancellable. Tests cover repeated hours, missing hours, 30-minute transitions, day counts, session boundaries, ties, clipping and cancellation. Passed 400 tests with three gated benchmarks, both modes, smoke, twelve focus cycles and twelve AX checks including all 24 bars. Inspected compact English and Portuguese previews. Pressing a synthetic date exposed Timeline interval controls in both modes and languages. Verified with the subsequent rating history build.

### Time zone search for CSV

Search the Mac time zone list by city or region with case, spaces, underscores and diacritics normalized. The initial accessibility check caught an unnamed search field. Added its label and validated the combined city and localized zone name separately from the list order. Passed 397 tests with three gated benchmarks, modes, smoke, eight keyboard cycles and eight accessibility checks. Inspected both setup and results in English and Portuguese at compact width. Universal build including undo passed. On arm64 the isolated menu samples loaded in 0.16–0.18 s and the two dashboard samples in 0.47 s. Intel workflow 52357438303 for 7a86bc0 reached universal packaging.

### Reversible Professional time import

Only the originating store can commit a review or reverse its latest receipt. The in-memory receipt contains exact stored values. One transaction rejects any changed, deleted or invoiced row and rolls back prior deletions, preserving unrelated work. Passed 396 tests with three gated benchmarks, modes, smoke, eight keyboard cycles and eight accessibility checks. Both compact language previews show dates and duration independently of the displayed reporting range. ARM workflow 52353321303 expired without a runner due to hosted capacity. Universal packaging and isolated arm64 startup passed with the time zone search.

### Reviewed work CSV import

The Professional ledger now previews single-person CSVs in isolation, requires explicit selection, rejects overlaps across workspaces and rechecks the timer cutoff and project snapshot during a single write. Fixtures exercise local files, escaped fields, mixed authors, the 2,000-row limit, malformed dates, 30 and 60 minute clock changes, cross-midnight work, cancellation, stale state and millisecond UTC round trips. Passed 395 tests with three gated benchmarks, modes, smoke and twelve navigation cycles. The initial AX harness selected Financials in place of CSV. Corrected the route and passed twelve AX checks including three eligible and two skipped entries. Compact PT and EN previews and isolated Select all and Clear actions showed 02:30:30 and zero, respectively. No personal files or external export accounts used. Hosted Intel 52350079778 on deb589f passed the complete workflow including packaged x86_64 startup. Local universal build with isolated arm64 startup passed. CSVs used synthetic records only.

### Jira Cloud issue review

One-time public issue reads accept up to ten distinct keys at a single Jira Cloud site, with a bounded response total and no credentials, cookies, redirects, stored connection or scheduled access. Offline import supports one issue or a page of v3 issues. Synthetic checks cover cross-site and moved-key mismatches, cancellation, identity, status, estimates, deadlines, duplicates and reviewed revisions. Passed 389 tests with three gated benchmarks, mode isolation, smoke and twelve focus cycles. Checked narrow PT and EN setup and review layouts. The accessibility check needed the source project in each label. Twelve AX checks passed after updating the two review fixtures. ARM run 52351600822 had no runner. No live Jira request was made. Local universal packaging and isolated arm64 MCP, menu and dashboard startup passed.

### Personal outcome history

Added a seven, thirty or ninety day view of saved outcomes before the reviewed date, open filter and text-only reuse into an empty draft. Uses existing personal retention. Covered both daylight saving changes and the new year. Passed 386 tests with three gated benchmarks, smoke, modes and ten navigation cycles. The first AX run found an unnamed input on Coach. Added its label and repeated all ten AX checks successfully. Checked synthetic windows in both languages, including empty and already populated days. Pressing Reuse on each open-only preview populated the editor. The prior day and saved outcomes are unchanged until explicit editing. Universal verification for this increment pending.

### Time Machine hour and app detail

The hourly sheet uses existing aggregates even after releasing sessions. Tested 24 local hours, missing periods, category filters, transitions across hour boundaries and the repeated autumn hour. Passed 385 tests with three gated benchmarks, smoke, mode isolation, ten focused navigation and ten AX checks, including all 24 value rows in PT and EN. Narrow previews verified. Built both architectures locally. Isolated arm64 startup passed for MCP, three menu configurations and two dashboards. Hosted ARM run 52348269613 had no runner. Intel 52350079778 on deb589f passed swift test including the GitLab receipt cases, smoke and modes. Packaging continues.

### Ranked profit breakdowns

Professional now cancels superseded report work, including grouping, splits, imported days, sorting and totals. Sorting by a new metric reuses the calculated groups. Added missing-rate, zero-revenue, stable ordering and cancellation checks across six dimensions with a 520-entry fee fixture. All 383 tests passed with three gated benchmarks, plus smoke and modes. Checked compact EN and PT views and eight keyboard cycles. AX inspection initially exposed only the row title. Switched to text representations and required spoken metric names in the tree. Rebuilt and passed all eight AX checks. Intel 52350079778 started testing deb589f. Universal verification pending.

### Personal week comparison

Compare a full week against its predecessor by local day and category. The sheet distinguishes gaps from observed days with zero use of the chosen category. Open either date in Timeline with the filter applied. Covered year changes, 23 and 25 hour days, sparse samples and partial intervals. Passed 381 tests with three gated benchmarks, mode isolation and smoke checks. Reviewed narrow PT and EN layouts, 12 focus cycles and 12 accessibility trees with no unnamed controls. Universal verification and the Intel receipt retest remain queued.

### GitLab receipt compatibility

Intel run 52348551032 reported two uncertain GitLab time receipts in synthetic tests. Avoid relying on optional fractional seconds in the platform ISO parser. Validate a complete, zoned timestamp and normalize only zero fractional parts. All seven focused tests passed on the local arm64 Mac, including offsets, subsecond mismatch and incomplete timestamps. Intel verification pending.

### Scheduled work gap review

Professional Calendar subtracts saved work across workspaces, clips the active timer and the day and excludes assignments to others. Verified half-open intervals across midnight, rollback on conflicting entries, changed plans, cancellation and no Personal access. The preview used to open a sheet twice as data loaded. Accessibility inspection encountered an AttributeGraph cycle and isolated preview processes had to be terminated. Updated the preview to await its blocks, replaced the nested list with a scrolling stack and repeated the checks. Passed 378 tests with three gated benchmarks, smoke, modes, narrow previews in both languages, ten focus cycles and ten accessibility checks. Hosted jobs 52345504073 and 52345787300 had no runner. Intel 52348551032 started on 710c16e. The next universal check will include the new review.

### Calendar arrow navigation

Monthly and weekly selection now keep a single keyboard focus across reloads. The first preview sent keys before initial focus, so it now waits for the loaded grid. Verified the Jan 31 → Feb 1 → Feb 8 → Feb 7 → Jan 31 sequence in both languages and layouts, 26 keyboard scenarios overall, six focus cycles and six accessibility trees. Monthly preview went from 73 to 43 Tab stops while individual days remained accessible. Passed 374 tests with three gated benchmarks, modes and smoke. The next universal check will include this change.

### Chronological agenda beside the monthly planner

The day list merges scheduled and logged blocks in chronological order. A date change can cancel reading and aggregation. Covered day and month boundaries, 23-hour and 25-hour days, running timers, mixed workspaces, isolation, stable ordering and complete entries for editing. Fixed a wrapped day number, an unnamed task field and a blank light-mode Plan control found in the previews. Passed 374 tests with three benchmarks gated, mode and smoke checks, narrow previews in PT-BR and English, 14 keyboard focus cycles and 14 accessibility checks. Universal build and native startup passed with the GitLab time review included.

### Reviewed time logs for GitLab.com

Added single-entry Professional review using GitLab’s [time log mutation](https://docs.gitlab.com/api/graphql/reference/mutations/#timelogcreate). Tests simulate a changed account, destination, task or entry, missing permissions, mismatched source, invalid tokens, overlapping requests, cancellation, timeout, malformed receipts and a second submission after reopening the database. Verified privacy of the request, the local submission marker and removal on clearing history. Passed 371 tests with three benchmarks gated, modes, smoke, 14 focus cycles, 14 accessibility checks and narrow previews in both languages. GitLab writes and authenticated reads still require a provider account test. Intel job 52339019821 passed at a40f4ab. The hosted arm64 job 52342767071 expired without a runner. Intel job 52345787300 is checking 16a7848.

### Explore weekly and Wrapped intervals

Passed 365 tests with three gated benchmarks, smoke and mode isolation. Covered January 1, category sums, absent categories, 23-hour and 25-hour days, reverse selection and cancellation. Fixed the invisible light-mode picker after narrow PT-BR and English previews. Passed 14 keyboard focus cycles, 14 accessibility checks including the selected category and 22 targeted keyboard scenarios. Universal build and native startup passed. Hosted arm64 job 52340825647 expired without a runner.

### Filter and bulk-edit unresolved categories

Review tracks selections across filters, limits bulk changes to the matching candidates and lists every pending change before write. Temporary bundles exercise exact MIME tags and legacy MIME declarations for six categories. Followed [Apple’s document type precedence](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html) when LSItemContentTypes is present. Verified ambiguous, inherited, unsupported, oversized, private, hidden and fixed entries, returning to automatic labels and time coverage. Passed 363 tests with three benchmarks gated, mode isolation, smoke, narrow PT/EN previews and eight focus cycles. Fixed a repeated spoken picker label and combined coverage labels and values. All eight accessibility checks then passed. Universal build and arm64 startup covered the new review UI before those final accessibility labels.

### One reviewed GitLab issue

Added GitLab.com to the issue creator in Professional Planning. Reused the GitHub review screen and added persistent field labels. Simulated requests checked the numeric project ID, title-only JSON, token handling, destination and visibility changes, issue permissions, duplicate submissions, malformed responses, wrong mode and linking by global issue ID. Passed 362 tests with three benchmarks gated, smoke, modes, narrow PT-BR and English previews, ten keyboard and ten accessibility checks plus four of each after the label change. Universal build and arm64 startup passed. Only unauthenticated public GitLab reads were tested live. Authenticated metadata and writes require a separate account check.

### App streaks and accessible interval values

App journey groups only consecutive recorded local days in the current range. Tested missing days, clipped sessions, repeated visits, midnight, earliest ties, a 47-hour spring weekend and a 49-hour fall weekend. Replaced two ambiguous optional comparisons with independent checks for start, end and duration. Passed 359 tests with three benchmarks gated, mode isolation, smoke, six focus cycles, six accessibility checks including table rows and order, keyboard navigation through intervals in both languages, narrow previews, universal build and native runtime.

### Process power in Diagnostics

Optional metrics now use two snapshots of this process. Tested units, zero, missing and reset counters. Passed 357 tests with three benchmarks gated, narrow PT-BR and English single and two-sample previews, four keyboard cycles and four checks of the accessibility reading order, universal build and native runtime. The optimized battery traces confirmed both stores again, with 15 s and 8 s idle delays and 20 s recorded before the gap. Both recovered the return to within 1 ms. The earlier hosted arm64 job 52337447456 expired without a runner. Intel run 52339019821 passed tests, smoke and mode checks and is building the universal app.

### Real battery scheduling and local context cancellation

On an unplugged Mac, the timer ran both preview stores through the same 20 seconds of activity, 65 seconds away and subsequent return. With adaptation enabled the real idle poll was 15 seconds and resumed at 95.58 s. Without it the poll was 8 seconds and resumed at 88.37 s. Both debug traces stored exactly 20 s and backdated the next session to 85 s within 1 ms. The optimized trace is running separately.

Six 65-second samples of the previous release configuration with synthetic 15-second foreground changes began and ended on battery. Menu CPU ranged from below the measurement resolution to 0.015%, final footprint 20.8–21 MiB, process power estimate 0.112–0.192 mW. Dashboard CPU was 0.20–0.277%, footprint 63.9–67.4 MiB and estimated process power 5.75–6.63 mW. Compilations overlapped these short samples. They measure the Chrona process with simulated workloads and cannot establish whole-machine battery life or quantify savings.

Mac & code now cancels obsolete context summaries even across records without context. Passed 356 tests with three benchmarks gated, mode checks, smoke, six keyboard and six accessibility checks in English and Portuguese, universal build and arm64 startup.

### Stop obsolete dashboard work

Cancellation now reaches app metadata, long sessions, per-hour boundaries, activity, focus, short visits and app journeys. The isolated keyboard check now waits for actual chart focus after one failed early dispatch. All keyboard paths passed in both languages, along with mode isolation and smoke checks. Passed 354 tests in the optimized suite, including the temporary disk and proxy, public reads and three performance cases. Preparing a loaded 15,000-row report and journey took 18.1 ms here. One million sessions took a median 0.669 s to compare in SQLite versus 2.758 s from history. The initial universal package passed native startup, then the final inventory change passed a new universal Xcode build. Intel run 52336256479 expired without a runner. Its replacement 52339019821 started on a40f4ab.

### Explore each app’s history

Replaced the static line in App journey with a shared date axis and per-app chart values built when this page is requested. Verified searches by localized category and tags, all six orders, missing days, midnight, clipped sessions and reverse selection. Passed 350 tests with three benchmarks gated, mode and smoke checks, narrow Portuguese and English previews with normal and Quartz rendering, keyboard range selection, navigation and accessibility order, universal build and arm64 runtime. Fixed low-contrast ordering in the light preview. Hosted arm64 run 52335562841 expired without acquiring a runner. Intel run 52336256479 was queued.

### Optional hourly GitLab.com checks

The public project ID stays on the authorizing Mac. Existing public GitHub and encrypted grants retain their previous behavior. Tests simulated reopening the store, a wrong device, a premature check, a valid refresh, an in-flight revocation and audit redaction. All 348 tests passed with three benchmarks gated, including credential-free reads of GitHub and GitLab.com. Passed narrow previews, 14 keyboard focus cycles, 14 AX checks, mode isolation, smoke, universal build and arm64 runtime. The hourly schedule used simulated time and a fixture. No personal grant was configured.

### GitLab.com public issues

Added token-free HTTPS reads, a temporary two-hour watch and matching JSON support. Verified a live GET of one public page from gitlab-org/gitlab (50 items) using CHRONA_PUBLIC_GITLAB=1 without credentials or persistence. Synthetic tests cover pagination, numeric paths, wrong projects, confidentiality, duplicates, permissions and review of title changes. Passed 347 tests with three benchmarks gated, mode isolation, smoke, twelve focus cycles and twelve accessibility inspections across five providers and the new review, narrow PT/EN previews, universal build and native runtime. Intel run 52336256479 was dispatched for 6045496.

### Calendar files for planned work

Professional Planning exports a local .ics file containing a deadline, selected blocks or both. The default event has a generic title. An independent parser (icalendar 7.3.3) verified two synthetic events, UTC and local date boundaries, punctuation and multi-byte text. Tests also cover invalid selections, line injection, the repeated hour, opt-in titles and the event limit. All 343 tests passed with three benchmarks gated. English and Portuguese narrow previews, keyboard and ordered AX checks, smoke, modes, universal build and arm64 runtime passed. No import into a personal Calendar account was attempted. GitHub Intel run 52329389410 passed on eb0c871. ARM run 52332006350 expired before acquiring a hosted runner.

### Reviewed Zapier task export

Professional Planning can send one open or completed task to a standard Zapier Catch Hook. Simulated requests verified the exact JSON, local dates across time zones, minimal fields, a stale edit, deletion, rejection in Personal, uncertain delivery and single use. Passed 340 tests with three benchmarks gated, modes, smoke, narrow PT-BR and English previews, ten accessibility and ten keyboard focus checks, universal build and arm64 runtime. Live Zap history and downstream checks require a configured account.

### Selectable activity by day type

Replaced the line across unobserved dates with a bounded bar chart shared with the keyboard-enabled dashboard plot. Passed 338 tests with three benchmarks gated, including a 23-hour day, 31-day boundary, gaps and adjacent pages. Both PT-BR and English keyboard runs selected two days, canceled a first selection and applied a custom period. Six navigation and six AX checks include the day type. Inspected narrow and wide previews, including Quartz rendering. No clipped last date in the reviewed plot. Smoke, modes, universal build and arm64 runtime passed.

### Personal comparisons by active day

Added searchable workday versus day-off averages for apps and categories. Verified uneven day counts, unobserved groups, midnight splits, custom workdays, ties, interval clipping, group totals and presence on only one side. Passed 337 tests with three benchmarks gated, smoke, mode checks, universal build, arm64 startup, narrow PT-BR and English previews, six focus cycles and six accessibility inspections. Both breakdowns check reading order and at least two complete text rows per language. The daily line chart still clips its last label in the narrow English preview.

### Optional work session on browser launch

The new Professional rule is local to this Mac and off by default. Mode simulations covered a missing launch, delayed foreground activation, process mismatch, crossing to an editor, manual stop, private apps, locking, ignored apps and quitting before activation. Passed 335 Swift tests with three benchmarks gated, smoke, isolated modes, keyboard shortcuts, six focus cycles and six accessibility checks in PT-BR and English, universal build and arm64 startup. No live browser launches or extension setup were required.

The earlier full passes completed with 302 focus cycles on 906de76 and 296 accessibility inspections on ddc70ea with zero unnamed controls. Manual VoiceOver and focus appearance checks remain open. GitHub ARM run 52328381099 passed for 39d4e4c. Intel run 52329389410 is still building eb0c871.

### Browser-initiated timer on quit

The Professional browser integration can bind each new timer to the browser process that sent Start. Added isolated mode checks for opt-in timing, different processes, other browsers, manual ownership, saving and revocation. Passed 334 tests with three benchmarks gated, smoke, mode checks, PT/EN previews, keyboard and ordered accessibility checks, universal build and native startup. Browser termination was simulated. No personal browser session was closed.

### Browser favorites by exact site

Optional manually typed hostname for a task and project. Preserved legacy favorites, private-tab exclusions and the built-in references. Synthetic tests cover different hosts and subdomains, HTTPS, draft protection, invalid names, duplicate associations, precedence and removal. Verified ten Chromium popup and inline combinations with intercepted fixtures, two simulated Firefox inline runs, browser packaging, smoke, mode isolation, 334 Swift tests with three benchmarks gated, universal build and native runtime. No browser profile installed or live site accessed by the tests.

### Review order and group labels

Removed repeated group labels from the import and Atlas pickers. The accessibility script now checks the progression through 12 more previews in two languages, including protected sources, public checks, import scopes, Zapier consent, category comparisons and chart values. All 24 ordered checks passed. Also passed 334 tests with three benchmarks gated, mode isolation, smoke, four affected focus cycles, universal build and arm64 runtime. Full keyboard and AX traversals running separately. Manual VoiceOver and unplugged checks remain open.

### Communication shortcuts and optimized desktop checks

Extended reviewed suggestions for Slack and Teams message links, Gmail, Google Chat, Google Calendar, Outlook mail and Outlook Calendar. No permissions added. Verified unsupported hosts, private tabs and label-only drafts, Chromium’s intercepted Slack fixture in PT/EN, Firefox’s simulated API and smoke. The full optimized suite passed all 334 tests including benchmarks and the public GET, disk image and TLS checks. Over one million synthetic sessions the comparison medians were 2.725 s for the reference and 0.665 s for the aggregate. The filtered dashboard median was 0.195 s. Verified universal DMG/ZIP, local signatures, checksums, matching payloads and native runtime using temporary output. No release or changes to the installed app. Intel 52329389410 and ARM 52328381099 running.

### Atlas comparison by app or category

Both periods contribute to the ranking, including items absent from the selected period. The chart shows up to twelve results. The searchable table includes all matches, exact durations and signed differences. Added checks for increasing, decreasing, equal, empty and subsecond cases. Verified masked PNG, PT/EN narrow windows, six focus cycles and six accessibility scans, mode checks, smoke, 334 Swift tests with three benchmarks gated separately, universal build and native launch. Intel 52329389410 queued for eb0c871 and ARM 52328381099 running for 39d4e4c.

### Prepare the selected Atlas chart

Skipped unused frame, daily and replay work across ten charts. Forward cancellation from chart and reference tasks, invalidate stale snapshots, reuse day boundaries, and fetch only SQL aggregates for period comparisons. The isolated mode check covers all ten data paths, synthetic cancellation and midnight splits. 334 tests with three benchmarks skipped, smoke, 16 navigation cycles and 16 accessibility scans, bilingual synthetic previews, universal build and arm64 launch passed. GitHub confirmed the hosted ARM capacity timeout on 52325191516 before compilation.

### Reviewed Zapier time exports

The saved Professional entry menu offers ClickUp and a one-shot Zapier Catch Hook. Verified strict destinations, optional fields, exact reviewed body, redacted audit scopes, single-use review, uncertain replies, changed/deleted rows and Personal rejection with synthetic requests only. No live Zap or external account. 334 Swift tests with three benchmarks skipped, disposable encrypted disk, public issue GET, loopback proxy, modes, smoke, narrow PT/EN review, ten keyboard cycles, ten accessibility scans, universal build and native startup passed. Intel 52322547576 succeeded on 27cb193, including DMG verification and packaged Intel runtime.

### Search the Planner review

New items match title and source project. Edits match both titles and the local project. Search ignores case and accents, stays local and excludes notes. Bulk changes affect only matches. Hidden selections block submission until revealed or included in the current results. Verified 331 tests with three benchmarks skipped, isolated mode and smoke checks, narrow layouts including no matches, eight keyboard loops and eight accessibility scans, universal app and native runtime. Intel 52322547576 still building.

### Editor declarations and resource baseline

Added temporary Mac bundle tests for inherited formats, cyclic declarations, conflicting categories, oversized lists and Viewer-only associations. 330 Swift tests with three benchmarks skipped, encrypted image, public GET, proxy, mode isolation, smoke, universal build and native startup passed. On the preceding diagnostics build, six isolated 65-second samples (four switches each) measured 0–0.015% mean process CPU at the menu and 0.215–0.292% with the dashboard open. Final physical footprints were 21.0–21.5 MiB and 66.6–71.8 MiB respectively. These are short AC samples, not battery results. Intel 52322547576 is still building.

### Optional longer Planner reads

GitHub, Notion, Asana, Linear and Todoist can retrieve ten pages on demand. Tested page counts, early stop and continuation failure, with 329 Swift tests passing including disposable encrypted disk, public issue read and loopback proxy. Three performance cases gated separately. Checked narrow PT/EN layouts, six focus loops and six accessibility scans, mode isolation, smoke, universal build and native runtime. No live account writes. Intel run 52322547576 for 27cb193 still building and ARM 52325191516 queued.

### Two-sample local diagnostics

Track scheduled checks separately from other samples in each mode and normalize by measured uptime. Display start/end power conditions, process CPU and memory and timing of the local daily query. Results stay on screen unless copied. Verified 328 tests with three benchmarks skipped, mode isolation, PT/EN previews, four keyboard cycles and accessibility scans after adding Copy metrics, universal app and isolated arm64 runtime. The Mac remained on AC. Synthetic comparisons do not validate battery drain. ARM run 52323396900 never acquired a hosted runner. Intel 52322547576 cleared Swift tests and is building.

### Encrypted hourly Planner reads

Extended one device-bound slot across supported task and project sources. Authenticated grants require explicit opt-in and local password unlock. Only encrypted destination and token plus nonsecret scheduling metadata enter Professional settings. No new automatic writes. Tested with temporary stores, synthetic Asana results, simulated restart, wrong passwords, device and mode checks, legacy public grants, cancellation and revocation, archive exclusion, restore cleanup, 14 PT/EN keyboard and 14 accessibility checks, secure inputs and narrow previews. 327 tests with three benchmarks skipped, smoke, mode isolation, universal build and arm64 startup passed. No live private account. Intel 52322547576 passed the earlier compiler failure and Swift tests, workflow still running.

### Linked Notion task pages

Reviewed [data source metadata](https://developers.notion.com/reference/retrieve-a-data-source) and [page creation](https://developers.notion.com/reference/post-page). Synthetic schema and receipt checks cover column renaming, trashed tables, changed destinations and exact title-only payloads. No live Notion access. 325 Swift tests with three benchmarks skipped, mode and smoke checks, four PT/EN keyboard and accessibility runs including secure input and confirmation order, universal build and arm64 runtime passed locally. GitHub ARM 52318213323 passed on d3606c7. Intel 52322547576 is still running.

### Reviewed Todoist creation

Added project checks and single-task creation via the [Todoist API](https://developer.todoist.com/api/v1/). Synthetic tests cover invalid destinations, extra label syntax, changed sharing, archived, deleted and frozen projects, an unmatched response and confirmed linking. 324 tests with three benchmarks skipped, smoke, modes, narrow PT/EN keyboard, secure field and accessibility checks including Asana and ClickUp confirmation regressions, universal build and arm64 runtime passed. No live token or remote write. The preceding Journal fix also passed local universal and native runtime checks. Intel run 52322547576 queued for 27cb193.

### Journal compiler compatibility

Split the phase delta row and its accessible text into a smaller SwiftUI expression after Intel run 52319456982 timed out during type inference on JournalView.swift. Local debug build, 323 tests (three benchmarks skipped), four PT/EN keyboard and accessibility runs passed. Narrow app comparison previews matched the preceding images byte for byte. Local universal rebuild in progress. Repeat Intel validation on this revision.

### Compare repeated tasks

Professional task review now compares average time per entry before and after a selected date. A temporary timesheet with a daylight saving transition, shuffled rows, excluded tags and unequal entry counts verifies the projection, strict minimums and setup cost. 323 Swift tests with three benchmarks skipped, isolated mode checks, smoke, narrow English and Portuguese previews, focus and accessibility checks, universal build and native arm64 startup passed locally. Intel 52319456982 failed to type-check the phase change table on 5315e59. The fix is being validated separately.

### Completed goal and limit history

A cancellable, read-only stream reevaluates completed periods when the history sheet opens. Tests cover a 23-hour day, exact thresholds, tagged and private activity, grouped focus, overlapping time off, multi-day visits, mode isolation, cancellation and agreement with Report across all three period types. 322 Swift tests with three benchmarks skipped, mode isolation, smoke checks, six PT/EN focus cycles and accessibility scans, universal build and arm64 runtime passed locally. The six scans found no unnamed controls. No manual VoiceOver test. Intel 52319456982 and ARM 52318213323 are running on earlier revisions.

### Browser task favorites

Added eight explicit Professional favorites, local draft reuse, per-entry deletion and pairing cleanup. Saving favorites no longer prompts a domain refresh. Verified storage and revocation in browser scripts, narrow PT/EN previews, six isolated Chromium cases, simulated Firefox controls in both languages and lint across four Firefox variants (one existing Android warning). Smoke, mode isolation, 320 Swift tests with three benchmarks skipped, universal app with matching Safari resources and arm64 runtime passed. No real profile or pairing used. Intel run 52311954350 passed on 14cd3a7. Runs 52319456982 and 52319457910 for 5315e59 still pending completion.

### Diagnose archive verification failures

GitHub run 52315700557 provided no failing command. Added named phases and disk tool output, up to three attempts for verification and read-only attachment, and a guard against reusing a partially mounted volume. Local failure injection verified recovery after a single verify or attach failure, rejection after persistent failures and checksum rejection before mounting. Fresh universal DMG and ZIP passed checksums, signatures, versions, matching architectures, MCP and arm64 launches. The original remote failure remains unconfirmed. No release tag or installation.

### Compare Personal phases without full dashboards

Journal phase summaries stream app IDs and bounds, check cancellation while reading, and reuse completed phases for a swap within the same history revision and focus setting. Added normalized app and category changes, including new and missing apps. Verified parity with dashboard focus groups, switches, clipping, hidden records and DST. On this Mac the optimized synthetic run measured 16.9 ms for 15,000 sessions versus 53.1 ms for the full dashboard. One million sessions took 1.21 s. All 319 optimized tests passed including public read, APFS, TLS and benchmarks. After adding the comparison UI and a normalization test, 320 debug tests passed with APFS and TLS, public read and benchmarks skipped. Narrow bilingual previews, six AX and focus checks, smoke, modes, universal build and arm64 launch passed. Intel 52311954350 passed on 14cd3a7. ARM 52315700557 passed tests and compilation on 8cff5da but archive verification failed without diagnostic output.

### Create tasks in Asana and ClickUp

Added two reviewed destinations sharing the existing cross-provider reservation. Confirmed the current Asana project and task and ClickUp list and task documentation. Tested parent changes, cancellation, mismatched confirmations, title-only sharing, import keys, mode isolation and concurrent requests with simulated providers. Local 318-test suite passed with APFS and TLS, public read and benchmarks skipped. Smoke, modes, narrow English and PT-BR previews, ten focus and accessibility checks, secure field and review order checks, universal build and arm64 runtime passed. No live task creation.

### Edit existing goals safely

Reworked Goals with individual progress, goal and limit filters, a searchable target chooser, editable durations and confirmation before removal. Stale edits fail without overwriting other rows. Goals powering an enabled shortcut require disconnecting in Rules first. Propagated cancellation into the goal summary task. Local 316-test suite passed with APFS and TLS, benchmarks and public read skipped. Narrow PT-BR and English previews, ten focus and accessibility checks, smoke, modes, universal build and arm64 runtime passed.

### Turn a simulation into a daily limit

Added a reviewed daily limit with optional off-day minutes for both histories. Optional typed filters preserve intersecting scopes without colliding with category names or app IDs. Restore, personal rule checks and notification totals use the same selection. Tested exact thresholds, repeated tags, hidden and private apps, invalid and duplicate limits, mode mismatch and independent stores. All 315 local tests passed with APFS and TLS, public read and benchmarks skipped. Verified PT-BR and English previews, twelve keyboard and AX checks, smoke, mode isolation, universal build and arm64 runtime. No real notifications or Shortcuts were fired. GitHub 52313539847 expired without acquiring an arm64 runner.

### Review observed days behind a forecast

Daily rows are split at local midnight and include zero-use days in the selected sample. Selecting a row resolves its visible contributing apps without another query. Added 23- and 25-hour day, threshold, cancellation and privacy checks. Local 313-test suite passed with APFS and TLS, benchmarks and public read skipped. Narrow bilingual previews, eight focus and accessibility combinations, modes, smoke, universal build and arm64 runtime passed.

### Resume public issue checks on one Mac

Professional can now remember one public repository path after a successful read with an empty token. A transactional deadline limits automatic requests across relaunch, network errors and competing readers. Revocation and copying history invalidate the saved permission. Tests exercised these cases using simulated refreshes. No authenticated account or live recurring access was configured. Local 312-test suite passed with APFS and TLS enabled, public read and benchmarks skipped. Verified narrow bilingual previews, ten keyboard and AX checks, smoke, mode isolation, universal build and arm64 runtime. GitHub 52310747585 and 52309083490 expired waiting for runners.

### Create and link a reviewed GitHub issue

Added repository metadata and visibility review, acknowledgment, an editable title, a second repository check, local task checks and a shared in-flight guard across GitHub and Linear. Tests covered changed and mismatched destinations, public visibility changes, duplicate submissions, cancellation, malformed confirmations, personal rejection and linking. Local 310-test suite passed with APFS, TLS and unauthenticated public issue read enabled, benchmarks skipped. Smoke, modes, narrow bilingual previews, keyboard traversal, secure field and accessibility order checks, universal build and arm64 launch passed. All issue creation tests used simulated responses. No token or real issue creation.

### Review long distraction sequences

Added a bounded list with adjacent app context, duration by app and arrow-key navigation. Active time excludes subsecond gaps. Ignored and private visits separate sequences. Cancellation reaches the session and focus scans. Local 306-test suite passed with benchmarks and public fixture skipped. Verified APFS, TLS, smoke, modes, keyboard traversal, AX names, narrow PT-BR and English previews, universal build and arm64 runtime. On the preceding universal build an isolated 40-second check measured transient dashboard physical footprints near 280 MB, dropping to 68.7 MB by 3 seconds in Personal and 66.1 MB by 6 seconds with both modes. The menu measured about 21–22 MB. These observations do not measure unplugged energy.

### Compare reductions with daily caps

Replaced full history reloads on each change with a screen-local breakdown and SQL totals. Simulations now consistently respect the dashboard filter, exclude ignored and private activity, and support category and tag targets. Tested day boundaries, clipping, repeated tags, sample scope, cancellation and mode isolation. All 304 optimized tests passed with APFS, TLS, public repository and benchmarks enabled. With a million synthetic sessions and 30 days selected, initial study preparation took 1.50 s and 20 app changes took 45 ms together. Smoke, modes, bilingual narrow previews, keyboard, AX names, universal build and arm64 runtime passed. GitHub Intel 52303613684 passed for ef23c8e. GitHub reported no available runner for 52308118667 and 52309083490.

### Inspect monthly capacity and days over capacity

Switched staffing to cancellable database reads and calculations. Verified DST, overnight work and blocks, holidays, day and month boundaries, Personal rejection and cancellation. Local 303-test suite passed with APFS and TLS enabled and public fixture and benchmarks skipped. Mode checks, smoke, bilingual keyboard and accessible names on four screens, narrow previews, universal build including the estimate chart and arm64 launch passed. No live staffing data or external requests.

### Compare task estimates by project or client

Planner reads the book and durations in one cancellable transaction. Tests cover grouped overruns, untracked completed work, delegation, running timer exclusion and Personal isolation. Local 300-test suite passed with APFS and TLS enabled, benchmarks and public fixture skipped. Checked modes, smoke, universal build and arm64 runtime. Reviewed both languages at narrow width, keyboard focus and accessible names. Replaced a blank task bar with the shared track and repeated previews, focus, accessibility and tests. The next universal build includes that visual adjustment.

### Review a day of Calendar timers

Added a selection sheet, project selector, live conflict checks, atomic queue validation and confirmation before canceling a batch. Verified 298 local tests including APFS and TLS with benchmarks and public fixture skipped. Smoke, mode isolation, universal build, arm64 runtime, narrow previews, focus cycles and control names passed in both languages. Used synthetic events. Real calendar delivery and spoken VoiceOver remain open. GitHub arm64 run 52305579583 passed for 24688ff.

### Reuse daily totals for the balance challenge

Replaced the full Memories dashboard load and per-adjustment session filtering with a compact read of app IDs and timestamps, plus the current mode's eligible settings and milestones. The page keeps aggregates. Cancellation checks cover reads, aggregation, long visits and streaks. Tested ignored and private activity, DST, group focus, milestones, mode isolation, thresholds and missing days. All 297 optimized tests passed including APFS, TLS, public repository and benchmarks. One million synthetic sessions took 1.46 s to load and 23 challenge changes took 26 ms in total. Verified smoke, modes, universal build, arm64 runtime, both languages in narrow previews, keyboard and named controls. Added and passed 14 focused AX order checks. Speech and manual focus indication remain open.

### Choose inclusive dates in local questions

Added a calendar control and paired date parsing. Tested DST, leap dates, follow-ups, reversed dates, future dates and invalid or multiple periods. The optimized 295-test suite passed with encrypted storage, proxy, public fixture and benchmarks enabled. With one million synthetic sessions the answer chart took 636 ms, the filtered dashboard median was 198 ms and aggregate comparison median was 707 ms. Verified smoke, modes, PT-BR and English layouts, universal ZIP and DMG and arm64 runtime. Full keyboard traversal passed 198 synthetic language and screen combinations. macOS accessibility inspection passed 192, with no unnamed controls. Verified the new date controls and both Ask screens separately in both languages. These checks do not verify spoken VoiceOver output or every focus indicator.

### Document and meeting suggestions in the browser

Added ten service-only labels, including seven for documents and boards and three for meetings. The headless Chromium check exercised the popup with an intercepted Confluence document and verified the exact draft in PT-BR and English. Firefox tested the removable control with simulated extension APIs. Checked malformed, private and unrelated URLs, isolated packages, smoke, modes, APFS, TLS, universal build and arm64 launch. Local 293-test suite passed with benchmarks and public fixture skipped. No website grants or real profiles changed. Real toolbar and account checks remain open. GitHub 52302055075 expired before acquiring a hosted arm64 runner.

### Ask about an app, tag or category in a project

Added explicit project qualifiers to the bilingual local question parser and both sides of comparisons. Periods use the same database snapshot. Tests confirmed matching charts and records, ignored apps, recorded assignments, zero matches, missing periods and ambiguous names. Local 293-test suite passed with public fixture and benchmarks skipped. Verified APFS, TLS, smoke, modes, narrow PT-BR and English layouts, keyboard checks, focus cycles, universal build and arm64 launch. Accessibility inspection found a missing search label in Linear staffing. Added explicit labels for both fields, rebuilt the debug app and verified 32 targeted language and screen combinations plus both project tag charts with no unnamed controls. Full inspection and spoken VoiceOver review are separate.

### Cancel stale task summaries

The Professional task list now reads plans and saved entries together using a cancellable database read. It skips the active timer in SQL and checks cancellation while clipping, skipping and overlapping sessions. Separate sheets keep the original saved entry even when the period refreshes. All 291 local tests passed with benchmarks and the public fixture skipped. Verified isolated histories, accurate cross-boundary totals, cancellation during both scans, APFS, HTTPS, smoke, bilingual narrow layouts and focus cycles, universal build and arm64 launch.

### Import selected Linear workspace members

Added a read-only directory sheet to Professional capacity planning. No access is granted by adding a name. Reviewed PT-BR and English forms and conflicts in narrow previews and checked keyboard loops. Local 289-test suite passed with public fixture and benchmarks skipped. Covered pagination, duplicate identities, name conflicts, renamed people, cancellation, stale edits, capacity and history separation. Mode checks, smoke, APFS, TLS, universal build and arm64 launch passed. Provider data was simulated. Live account and VoiceOver verification remain open.

### Review one QuickBooks invoice

Professional can check and submit a US service invoice with separate environment, read and write decisions. Sandbox is the default. The local suite of 286 tests passed with the public fixture and benchmarks skipped. Covered changed account settings, duplicate numbers, stale ledgers, provider faults, timeouts and mismatched receipts using injected responses. No Intuit accounts were accessed. Verified mode separation, APFS, HTTPS, smoke, both languages in narrow windows, keyboard focus, universal build and arm64 launch. Live accessibility and provider verification remain open. GitHub completed Intel 52297681057 at 5822540 and arm64 52298501173 at b72d010.

### Temporary read sessions for planning

Added optional foreground checks with a two-hour expiry and revocation. Results require explicit review and stale selections fail closed. Tested cooldown, mode separation, late data after cancellation, wrong source, expiry and read errors with isolated stores. Mode checks exercised closing the dashboard, pausing and locking. Local 282-test suite passed with benchmarks and public fixture skipped. Verified encrypted storage, HTTPS, smoke, narrow PT-BR and English windows, focus cycles, universal build and arm64 runtime. Repeated external account requests and live accessibility inspection remain unverified.

### Create and link a Linear issue

Added an explicit team read, editable shared title, confirmation and local source link for previously unlinked Professional tasks. Tests used synthetic responses for paging, secure request boundaries, changed teams, concurrent actions, ambiguous responses and local edits during submission. No external issue was created. The 280-test suite passed with benchmarks and the public fixture skipped. Verified encrypted storage, HTTPS, PT-BR and English team, title and review layouts, keyboard focus, smoke, mode separation, universal build and arm64 runtime. Accessibility inspection and live provider verification remain open.

### Ask about recent hours and local parts of the day

The local grammar supports elapsed windows, day parts and paired comparisons. Added hourly chart bins for recent windows spanning midnight. Narrow previews exposed overlapping labels from a short first bin. Fixed label density and marked date changes. All 276 optimized tests passed including public GitHub, APFS, HTTPS and benchmarks. On one million synthetic sessions the answer chart query took 612 ms and the filtered dashboard median was 184 ms. Verified keyboard checks, PT-BR and English layouts, smoke, modes, universal ZIP and DMG contents and arm64 launches. Added accessibility inspections for recent answers, time entry sheets, ClickUp and planning edits. Live accessibility checks await an unlocked session. GitHub 52296944040 could not acquire an arm64 host.

### Reconcile existing plans by field

Added an explicit Professional update review for imported tasks. One local transaction validates the original book, incoming page and destinations. Verified field selection, preserved notes and blocks, missing provider fields, daylight saving, duplicate matches, completion, cross-source and mode isolation, stale reads and rollback after an invalid addition. Fixed a loading race and clipped import sheet found in narrow previews. Verified PT-BR and English review, intake, routes and focus cycles, keyboard tests, local 273-test suite with benchmarks and public fixture skipped, encrypted APFS, HTTPS, modes, smoke, universal build and arm64 launch.

### Review and post one ClickUp time entry

The Professional task list now offers a single-use check and a separate confirmation. Tests used injected responses for exact payloads, task and workspace checks, conflicts, source binding, cancellation, changed local entries, timeouts and conflicting receipts. No live account was used. Local 270-test suite passed with three benchmarks and the public repository test skipped. Verified encrypted storage, TLS, modes, smoke, universal build, arm64 runtime, narrow PT-BR and English windows and focus cycles. Live provider behavior and concurrent edits from other devices remain unverified.

### Inspect timesheet totals

Added day and project detail sheets with cancellable, on-demand billing filters. Tested both DST transitions, cross-midnight splits, projectless tasks, preserved IDs, totals and cancellation. Local 266-test suite passed with three benchmarks and public GitHub skipped. Verified narrow PT-BR and English windows, focus loops, encrypted APFS, TLS, modes, smoke, universal build and arm64 launch. Intel Action 52294137220 succeeded at aa3db7d. Action 52294138044 for the same revision expired without an available arm64 host.

### Interrupt outdated timesheet requests

Professional hours and accounting data now share a database snapshot. The reader excludes the running timer and releases the database before grouping. Added cancellation checks during filtering, calendar splitting and financial calculations, with guards against obsolete responses and errors. Local 264-test suite passed with three benchmarks and the public repository test skipped. Verified encrypted storage, HTTPS proxy, mode isolation, smoke, narrow English and PT-BR layouts, focus cycles, universal build and arm64 launch. System accessibility inspection is pending while the Mac is locked.

### Reviewed Xero draft creation

Added an explicit Professional confirmation for a single unpaid invoice, active contact and duplicate checks, a last-moment book check, create-only submission and conservative handling of unknown outcomes. Only simulated requests were executed. No live Xero or accounting provider fields were used. Tests cover wrong mode, changed payment, duplicate, wrong contact, payload minimization and unexpected response. Reviewed narrow English and PT-BR sheets, verified focus loops, smoke, isolated modes, universal app and arm64 launch. Local 262-test suite passed excluding the three benchmarks and public network fixture. Verify in a demo organization before relying on this flow.

### Select chart ranges from the keyboard

The main usage plot and answer charts now keep a keyboard anchor while extending or reversing a selection. The selected range and sum are available to accessibility clients. Isolated AppKit key events verified forward, reverse, cancellation and selection of a two-day range in English and Portuguese alongside existing keyboard tests. Inspected both shortcut sheets. Local 259-test suite passed with three benchmarks and the public fixture skipped. Encrypted APFS, HTTPS, smoke, mode, universal and arm64 launch checks passed. Manual VoiceOver is pending.

### Explore answers as a chart

On-demand calendar bins reuse the cached SQL statement for clipped comparison totals. Checked both DST transitions, hidden apps, project and tag filters, partial windows, midnight, gaps and year changes. All 259 tests passed locally in release configuration including encrypted APFS, HTTPS, public GitHub and benchmarks. One chart aggregation measured 8.6 ms for 15,000 sessions and 612 ms for 1,000,000 sessions on this Mac. Both matched reference totals. These measurements exclude drawing. Mode checks, smoke, universal build and arm64 runtime passed. Reviewed narrow PT-BR and English charts and verified keyboard focus loops. GitHub 52291456475 expired without a hosted arm64 runner.

### ClickUp task review

Open home-list tasks can come from a single read, a JSON response or the existing local file intake. Tests used synthetic responses for time zone conversion, estimate rounding, closed and nested work, optional list matching and capped pagination. Verified the 257-test local suite with three benchmarks and public repository check skipped. The encrypted volume, proxy, smoke, mode isolation, narrow English and PT-BR dialogs, keyboard cycles, universal build and arm64 runtime passed. No live account was used.

### Choose project destinations per task

Task imports support manual overrides and optional matching for explicit project names. Automatic local feeds keep their fixed destination. Reviewed narrow PT-BR and English fixtures, corrected clipped dates and tested the routes, intake and feed keyboard loops. All 150 existing focus cycles passed across two languages, with the new sheets checked separately. Accessibility tree checks remain blocked by the locked session. The local 255-test suite passed excluding benchmarks and public network fixture. Encrypted APFS, HTTPS proxy, smoke, mode isolation, universal build and arm64 runtime passed. GitHub run 52290003373 verified Intel packaging and launch for 42ac996.

### Linear issue and project intake

Professional supports reviewed JSON, opt-in local intake and one-time read-only queries. Checked GraphQL field shapes against Linear's published SDK 104.3.0. Synthetic tests covered pagination, errors inside a successful response, duplicate IDs, skipped closed work, project feed, audit and mode isolation. Local 253-test suite passed with three benchmarks and the public GitHub fixture skipped. Encrypted APFS, proxy, smoke, mode checks, universal build and arm64 runtime passed. Reviewed both dialogs in narrow PT-BR and English previews and checked their focus cycles. Live credentials, background provider sync and issue creation remain unverified or unimplemented.

### Firefox review from the current tab

Optional Firefox inline build verified with web-ext lint, package permission checks and simulated extension messaging. Playwright Firefox checked the real button in intercepted pages in Portuguese and English with mouse, keyboard, dismissal and reload. Three repeated runs cleaned up isolated profiles. Chromium popup and inline tests passed in both languages. Smoke, universal build and arm64 launch passed. Real Firefox installation, toolbar and paired end-to-end flow remain unverified. GitHub run 52289124187 expired without a hosted arm64 runner.

### Project questions and source records

Project ranking, period comparisons, app details and source pages use recorded session assignments. Unassigned foreground time remains visible. Examined narrow Portuguese and English previews and checked both keyboard loops. Local 250-test suite passed with three performance checks and public GitHub fixture skipped. Encrypted APFS, HTTPS proxy, mode isolation, smoke, universal build and arm64 launch passed. Accessibility tree verification awaits an unlocked session.

### Ask about app tags

Tag totals, comparisons and drill-downs now use the visible Personal history and show filtered source sessions for the selected period. Local suite of 248 tests passed with the three performance tests and public network fixture skipped. Encrypted storage, HTTPS proxy, mode isolation, smoke, universal build and arm64 runtime passed. Inspected narrow Portuguese and English previews and checked both keyboard loops. macOS accessibility inspection remains pending while the login session is locked.

### Personal routine intervals

Added a keyboard-selectable list of civil-day segments as a text alternative to the ideal and actual activity tracks. A cancellable load now prepares one ordered pass over the foreground intervals. Upcoming time is separate from elapsed gaps. Tests cover cross-block sessions, categories, confidential rows, rest days, future dates and both daylight-saving transitions. Reviewed narrow Portuguese and English layouts. Both languages passed forward and reverse focus cycles and real arrow selection within the preview window, along with dashboard, timesheet and Atlas keyboard regressions. Rerun AX and VoiceOver while unlocked. 246 tests reported with four optional checks skipped. Mode isolation, smoke, universal packaging and arm64 runtime passed.

### Firefox timer and optional page menu

Added timer-only Firefox packages with temporary activeTab access and an optional page gesture. Firefox now requests data permissions at pairing or when suggesting task codes. A legacy domain key cannot be activated by granting access for task suggestions. Re-pair domains explicitly after updating. The host installer refuses unrelated registrations and symlinks. Tested simulated consent, denial, revocation, private tabs, expired and one-use drafts, native framing and temporary registration. Mozilla web-ext lint found no issues in either timer build and one Android version warning for the combined add-on. Live Firefox delivery remains open. Chromium passed all four isolated Playwright runs. Smoke, modes, universal package, bundled Safari resources and arm64 runtime passed. All 244 optimized tests ran, including TLS, image, public issues and benchmarks. For one million synthetic sessions the filtered dashboard median was 185 ms against 2.56 s for the reference path. The aggregate comparison median was 627 ms against 2.62 s. GitHub verified d436ffa on both architectures.

### Single Stripe event lookup

Added a separate Professional action to read a Stripe Checkout event using a locally installed and authenticated CLI. The executable path is displayed and rechecked. The request uses fixed arguments, a constrained event ID, no inherited API key, a 1 MiB response limit, cancellation and a timeout. The event ID must match. The normal manual confirmation and stale-book checks remain mandatory. Synthetic command fixtures verified argument boundaries, cancellation, timeout, oversized output, mismatch, nonzero exit and no changes before confirmation. The local 244-test run skipped three benchmarks and the separate public GitHub check. Mode isolation, smoke, narrow PT-BR and English previews, keyboard navigation, universal build and arm64 runtime passed. AX inspection remains pending while locked. No real Stripe account or credential was used.

### GitHub Issues in planning

Tested a credential-free read of this public repository against api.github.com with CHRONA_PUBLIC_ISSUES=1. Synthetic tests checked isolation of credentials, paths, pagination, pull requests, duplicate imports after renumbering and removal of descriptions and authors. The 242-test run included the public read, TLS and encrypted image checks with three benchmarks skipped. Verified the narrow form in both languages and keyboard navigation for four providers, mode isolation, smoke, universal build and arm64 runtime. The Mac was locked for AX inspection. Recheck work.github and work.draft while unlocked. Private repositories remain untested with a real token.

### Professional project drafts through Shortcuts

Added an opt-in App Intent that accepts one name for review. Added a scoped local audit and revocation, cleared pending drafts on close, lock and history replacement, and kept MCP read-only. Verified the packaged action with local authentication, nine actions and 19 compiled Portuguese labels using `python3 scripts/check-shortcuts.py`. The isolated mode test covers default denial, mode boundaries, pause, protection, input constraints, duplicate requests and discarding drafts. Both languages passed the seven-stop keyboard loop. Inspected narrow previews. The locked Mac returned its AX application as its own window. The accessibility script now identifies this unavailable session and rejects invalid roots. Rerun `swift scripts/check-accessibility.swift work.draft` while unlocked. Testing delivery via the system Shortcuts app remains open. 238 tests reported with three benchmarks skipped, smoke, mode checks, universal packaging and arm64 runtime passed.

### Cancellable budget projections

Changed the detached Professional budget query to a task-scoped asynchronous GRDB read and moved projections out of the database queue. Added cancellation checks per project and block. The view discards out-of-date successes and failures. The isolated test cancels a read, then checks another forecast with saved, non-billable, running and assigned work. Local suite reported 238 tests with three benchmarks skipped. Both fixture integrations, mode isolation, smoke, universal build and arm64 runtime passed.

### Asana project tasks

Added one-time project reads, reviewed JSON and optional folder intake. Tested fixed origin, offset handling, malformed project IDs, incomplete rows, skipped completed tasks and local day conversion in São Paulo with synthetic responses. Local suite reported 238 tests with the image and TLS fixtures enabled and three optional benchmarks skipped. Both desktop languages passed keyboard and accessibility checks for the connector. Reviewed narrow windows in both themes. Mode checks, smoke, universal packaging and arm64 runtime passed. A live Asana account check remains open.

### Atlas keyboard navigation

Reproduced the 256-stop limit on both annual Atlas views. The redesigned windows completed forward and backward loops in 51 stops per language with one calendar control. Direct key dispatch inside each synthetic preview moves one week and one day in both directions and selects the expected day with Return. AX checks now require a single labeled selector with a date and value. Inspected narrow PT and EN layouts, a forced Quartz preview and exported month labels. Local checks include 235 tests with three optional benchmarks skipped, encrypted APFS, HTTPS proxy, mode isolation, universal build and ARM runtime. Manual VoiceOver checks remain separate.

### Approved days in Capacity

Added signed and unsigned review previews for people other than This Mac. Imports keep existing dates by default. Overlap updates and full replacement require confirmation when saved totals would change. A full replacement preview lists days that would be removed. On save, the transaction rechecks the roster, active contributor, approval and age. A test with separate temporary Professional stores and generated in-memory identities exchanged real request and response files, verified sender and recipient, checked expiry and revocation, then added approved days to the forecast. A second test covers three policies and stale edits. No physical two-Mac or real Keychain pairing was performed. 235 local tests with three benchmarks skipped, encrypted APFS, HTTPS proxy, mode, smoke, universal packaging, ARM launch, PT/EN focus and AX checks passed.

### Revocable client links behind a user-operated HTTPS proxy

Temporary view defaults to the local Mac. The new sharing mode requires a separate proxy confirmation. It keeps the same loopback-only listener, checks the configured host and HTTPS forwarding header, rotates links and records the approved fields without addresses. Synthetic tests cover scope, host and header handling, one active snapshot, statement redaction, revocation and expiration. An isolated Apache process on this Mac forwarded a verified TLS request to Chrona using a temporary certificate and a synthetic statement. No public service, DNS or client data was involved. Run CHRONA_PROXY_TEST=1 swift test --filter TemporaryPortalTests on macOS with Apache, Python 3 and OpenSSL to repeat it. Local results include 233 tests, three optional benchmarks skipped, encrypted APFS, smoke, mode, universal packaging, ARM launch and PT/EN keyboard and AX label checks. Off-device deployment remains unverified.

### Accounting balance comparison

Professional checks up to twenty selected invoices from a single client statement against a QuickBooks Online or Xero JSON response or one direct GET. The code and customer checks use the same accounting export as the CSV. Unknown currencies and duplicate, stale or unselected records cannot silently match. The two platforms share the ephemeral, bounded provider reader. Synthetic responses and request construction, local file reads, link rejection, a partial payment, credits, audit scope and a changed ledger were tested. No external accounts or credentials were used. Local results include 230 tests with three optional benchmarks skipped, encrypted APFS, smoke, mode, universal packaging and native ARM launch checks. Keyboard navigation passed in both languages for accounting and each connection dialog. AX checks include results and enforce secure fields on all four connectors.

### Searchable Atlas values

All ten Atlas views have a keyboard-friendly list with a localized filter. The chart and list share category grouping and calendar tie breaks. Opening a list pauses playback and captures the displayed mode. A debug isolation fixture verifies all ten with three synthetic sessions. The full preview suite passed 114 PT/EN AX inspections and 118 keyboard walks before adding the new sheet, with separate PT/EN runs on the final reader, both Atlas pages and dashboard shortcut checks. The AX test now requires actual rows after an empty initial preview exposed a timing issue. Local checks passed with 227 tests including encrypted APFS, three optional benchmarks skipped, mode isolation, universal packaging and ARM runtime. Manual VoiceOver and focus visibility review remain open.

### Automatic planning intake

Professional can watch one JSON path on this Mac for new tasks or zero-rate projects. The initial read establishes a baseline. The next read and previous stamp comparison run at utility priority. The transaction checks the current grant and destination, handles manual duplicates and logs scope. Tests cover rollback, folder replacement, symbolic links, device mismatch, revocation, manual and automatic overlap, partial pages, history deletion and restoration. 227 local tests with three optional benchmarks skipped, encrypted APFS, isolation and smoke checks passed. The setup, reviewed import and both provider dialogs passed keyboard and AX label checks in PT and EN. Real provider accounts and Shortcuts were not used. Universal packaging and ARM launch checks passed. All 227 release tests passed including the three benchmarks. On one million synthetic sessions, median comparison took 679 ms versus 2.79 s for the reference and app filtering took 205 ms versus 2.73 s for full loading. Both comparisons checked equal output. These are query timings, separate from dashboard launch.

### Hosted verification

[Run 52281029161](https://github.com/thiagomiranda3/Chrona/actions/runs/52281029161) passed on the macOS ARM runner at 5b6687a with tests, smoke, mode isolation and universal disk image verification. This includes changes through Personal smart reminders. The same revision passed native Intel launch tests in [run 52281100404](https://github.com/thiagomiranda3/Chrona/actions/runs/52281100404).

### Native Intel verification

[Run 52276350331](https://github.com/thiagomiranda3/Chrona/actions/runs/52276350331) passed on a hosted Intel Mac at c201123. Tests, mode isolation, the universal package and disk image, MCP, all three menu configurations and both dashboards completed. This exercises the Intel chart fallback after the earlier dashboard crash. Changes after c201123 still need CI.

### Personal smart reminders

Added custom reminders with foreground targets, local weekdays and times, optional minimum session length, message privacy, one-hour snoozing and daily skips. The checks share the existing activity loop. Personal-only persistence rejects stale edits. The mode test verifies transfer disables reminders. A separate full encrypted transfer test checks restoration from the document, including a disabled message preview at the destination. A temporary store covers ordinary history deletion, replacement, app exclusions, snooze and the spring clock change. Local results include 224 tests with three benchmarks skipped, encrypted APFS, smoke, mode, universal build and ARM launch checks. PT/EN Rules and the editor passed keyboard and accessibility label tests. Notification delivery was not exercised on a real account. Fixed literal newline escapes in three Git ignore rules. Matching test paths are ignored and no matching files are tracked.

### Workspace and Git activity

Extended the existing local timestamp counter into a paginated comparison with editor durations by day. Added explicit scope logging and invalidation after a workspace, view or consent change. A real throwaway repository and synthetic timestamps covered parent discovery, overlap, midnight, daylight saving, bounds and clipping. Local results include 221 tests with three optional benchmarks skipped, encrypted APFS, mode isolation, universal build and native ARM runtime checks. PT and EN labels and keyboard cycles passed for the detail view. GitHub ARM 52276351633 expired without acquiring a hosted runner.

### Personal experiment cancellation and scoring

Reproduced a stale error path in StudyView by code review. Replaced both history reads with cancellable dashboard queries and retained only card metrics. Canceled or superseded loads no longer publish results or errors. Scoring advances through sorted daily windows and handles spanning sessions. Synthetic release comparison on this Mac with 90,000 sessions and 180 days measured 553 ms for the reference calculation and 4.48 ms for the new calculation once. This measures scoring only. Both results agree. Tests cover spring and autumn time changes, cancellation and mode boundaries. Local suite reported 219 tests including encrypted APFS with three optional benchmarks skipped. Ran the three ExperimentTests separately in release mode with the benchmark enabled. Universal build, ARM runtime and mode checks passed. Added a missing hypothesis label. PT/EN preview checks have 36 focus stops and 41 named controls per language.

### One-time Calendar timers

Professional Tasks supports queued, non-billable timers with a second EventKit check and cancellation. The isolated monitor test injects an already verified occurrence, checks a start two seconds late and an end observed ten seconds late, protects a manual timer, skips missed starts and tests idle, lock and disable. Event identity, renames, overlaps, project validity and grace periods have dedicated checks. 216 tests reported, two optional benchmarks skipped, encrypted APFS, modes, smoke, universal build and ARM launch checks passed. PT/EN Tasks and event confirmation passed keyboard and accessibility label checks. Real Calendar access, delivery and background timing need separate verification.

### One-time planning connections

Added read-only queries from the Professional import sheet and a scoped record of each request. Synthetic requests cover provider paths and parameters, cursor handling, repeated cursors, bounds, failures and audit isolation. Real accounts, live network behavior and scheduled refresh are unverified. Local results include 215 tests with two optional benchmarks skipped, encrypted APFS, smoke, mode, universal build and local ARM runtime checks. PT/EN preview checks found three keyboard stops for Notion and two for Todoist, including named secure credential fields.

### Reviewed Professional planning imports

Import one local JSON result page at a time from Notion, Todoist or a generic producer. Explicit selection, a stable task reference, bounded file reads and a single Professional transaction protect existing plans. Local checks include synthetic partial imports, duplicates, isolation, stale selections, link rejection and calendar dates. 212 tests reported, two opt-in benchmarks skipped, encrypted APFS, mode, smoke, universal build and local ARM runtime checks passed. PT/EN keyboard loops covered the nine-stop import preview and 39-stop planning page with no unnamed controls. GitHub 52273812165 expired waiting for an ARM runner. Intel 52276350331 started.

### Professional foreground timers

Implemented explicit local app rules using the existing activity state machine and its confirmed input checkpoints. Manual and browser timers keep ownership. The isolated mode test checks backdated idle stops, recovery between samples, lock, manual suppression, app changes, anonymous activity, disable and transfer. The first keyboard run found a reverse focus mismatch in embedded Settings controls. A dedicated PT/EN sheet passed both four-stop keyboard cycles and all labels. Local results include 209 tests with two opt-in benchmarks skipped, encrypted-image checks, mode isolation, universal build and ARM menu, dashboard and MCP launches. Intel check 52273812117 expired before acquiring a hosted runner. Native runtime validation remains open.

### Temporary client statements on this Mac

Added an opt-in loopback snapshot with expiry and immediate revocation on lock or dismissal. It excludes checkout links. Remote hosting remains open. Local run reported 207 tests with two opt-in benchmarks skipped, including an encrypted APFS pass. Mode checks covered lock, the universal build passed ARM runtime checks, and PT/EN keyboard checks cycled through the two statement sheets. The accessibility pass exposed a missing payment field label and a date locale issue. Both sheets passed the repeated label checks after correction.

### Inline task controls and dual runtime

Generated Chrome, Edge and Brave variants passed smoke and permission checks. In headless Chromium in both languages, exercised a real isolated page control with a synthetic Jira page. A disposable build alone received a test host grant to stand in for the toolbar gesture. Pinning twice kept one control, clicking opened a draft and reload cleared it. Native toolbar activation on branded browsers remains pending. The universal build passed MCP, menus and dashboard startup on Apple Silicon and under Rosetta with the updated Intel chart path.

### Activity calendar and native keyboard navigation

In isolated debug previews, 94 of 98 initial focus-loop checks passed. Both Activity calendars in both languages exhausted the original limit of 256 steps. A single navigable year grid replaces the hundreds of individual buttons. All four retests passed with cycles of 37 Personal or 32 Professional controls. The accessibility scan found no unnamed controls on those views. 203 regular tests plus encrypted APFS passed, including leap dates, week starts and calendar hit testing. Real VoiceOver reading order and visible focus in every state remain open.

### Intel graphics compatibility

Native Intel run 52269499558 passed Xcode 26.3 tests, mode, smoke, package, archive verification, MCP and all three menu launches on 22a9669. Opening a dashboard aborted in MTLLoader with the same assertion as [runner-images issue 15251](https://github.com/actions/runner-images/issues/15251). Ten custom plots now share geometry between SwiftUI on Apple Silicon and Core Graphics on Intel. Inspected the corrected Quartz dashboard previews in Portuguese and English, confirmed stacked bars and category arcs and repeated local tests, shortcuts and mode checks. Native Intel dashboard retest pending.

### Offline Stripe event matching

202 regular tests plus encrypted APFS passed, including opt-in reference generation, stale balances, duplicate event types, payment backup, limited currency scope, test-mode rejection and oversized files. Mode check and accessible labels passed for the review sheet and checkout links in both languages. Rebuilt the universal app and exercised arm64 previews and MCP. Synthetic files only. No provider account, webhook, credentials, charges, refunds or external messages.

### Optional Chromium page menu

Verified native popup opening, worker, local synthetic pairing, persistence, removal and unavailable page data before a gesture on a disposable headless Chromium profile in Portuguese and English using Playwright 1.66.1. Simulated exact, stale, wrong-frame, changed-tab, unpaired, private and failed popup requests for three packages. Smoke, universal build and arm64 runtime checks passed. The real context-menu gesture, native forwarding from branded browsers and extension distribution remain pending.

### Selected attachment copies

200 regular tests, encrypted APFS, local mode and keyboard checks, universal build and arm64 previews passed. Verified single-folder output, duplicate names, independent repeated copies, unselected files, missing originals, cleanup and destination identity with temporary files. Preview can inspect nested sheets and locking dismisses them from the inside out. Checked English and Portuguese narrow layouts and all 59 named controls with the copy sheet open.

### Fixed-fee profitability

198 regular tests and encrypted APFS passed. Tested DST and cent conservation, invoiced overrides, currency and scope, all six dimensions, zero-hour projects, stale saves, invalid restores, Personal isolation and MCP exclusion. Rechecked mode isolation, smoke, universal build and arm64 startup. Reviewed both languages and inspected accessible names on the editor, task split and client summary. Price assumptions affect profitability only. Imported summaries do not carry per-project time.

### Repeated work review

195 regular tests and the encrypted APFS check passed including range clipping over DST, same-day fragments, team, project and tag boundaries, scenario costs and planner search. Verified isolated modes, the universal build and native arm64 previews. Checked the empty week and populated month at narrow width in both languages. The expanded screen had 46 named controls in each language. GitHub 52268649627 also hit the earlier planner error. Cancelled the still-queued Intel verification of that old expression to test the fix instead.

### Planning compiler compatibility

GitHub run 52267872225 on 6b13820 reached Xcode 26.3 and timed out type checking the planner filter expression. Split search from sorting in ChronaCore. Keep localized field text supplied by the app and look up projects once per search. Local tests cover steps, fields, status, workspace and all four sort choices. Both local planner accessibility checks found 42 labeled controls. A new GitHub run must verify Xcode 26.3.

### Document and support timer suggestions

Verified 28 task and document paths including private identifiers, prefix preservation, deceptive domains and inactive tabs in the shared popup and three generated Chromium packages. Checked both popup localizations in isolated WebKit, ran smoke tests, rebuilt the universal app and verified the arm64 menu, dashboards and MCP. Native browser pairing remains untested.

### Reminder scheduling and Intel verification

192 regular tests plus the encrypted image test passed in isolated stores, along with both language keyboard checks, mode isolation and smoke checks. Checked the universal disk image and ZIP including signatures and versions. Added an independent Intel verification path after GitHub reported macOS ARM runner capacity failures before checkout on aa61ac4 and 85328e5. Local Intel execution uses Rosetta. Native Intel CI and actual notification delivery still need verification.

### Professional budget warnings

191 regular tests and the encrypted image test passed, along with smoke, mode isolation, universal build and native runtime. Verified partial blocks at both ends of the next 30 days, completed and delegated tasks, exclusion of the running timer, near and reached limits and missing rates. Reviewed the narrow Planner and Financials in both languages. All 176 controls in the four accessibility snapshots had names. No background permission required.

### Profit estimates by work dimension

190 regular tests, encrypted image, smoke, modes, universal build and native runtime passed locally. Verified remote totals across a date boundary, local-only filters, negative and fractional rate rejection, missing rates, non-billable labor, overhead, primary tag selection and backup restore. Reviewed narrow Financials and hourly cost sheets in English and Portuguese. 190 controls across four screens had names.

### Week, team and stacked calendars

189 regular tests and encrypted image, mode isolation, smoke, universal build and native runtime passed. Tested a week ending in a 23-hour or 25-hour Sunday, overnight planned and logged entries, simultaneous assignments to different members and a final block crossing into Monday. Checked narrow Portuguese and English layouts including a year change. The four calendar views across both languages had 528 named controls and zero unnamed controls.

### Local file links on Professional tasks

188 regular tests, the encrypted image test, modes, smoke, universal build and arm64 runtime passed. Verified temporary local files, invalid references, duplicate rejection, replacement detection, stale edit rollback, Personal refusal and removal on deletion and restore. The Files tab had 54 controls with no empty names in each language. No user document or Finder window was opened. GitHub reported no available hosted macOS runner for aa61ac4. A later main run is queued.

### Professional task metadata

187 regular tests, encrypted image, modes and smoke passed. Old plans, invalid restore rollback, recurrence, numeric and date limits, duplicate names and MCP exclusion are covered. Reviewed both languages in narrow windows and inspected accessibility labels on the list and both editor tabs. Zero unnamed controls on these six surfaces after fixing search. Universal build and native runtime passed on the initial editor. Repeat with the final accessibility and dropdown refinements in the next build. Rechecked the desktop comparison for missed workflows.

### Idle threshold regression

Before the fix, exact one-minute sampling and a one-minute idle threshold could misclassify continuous input as a gap, dropping all 900 seconds in a synthetic trace. A second trace with typing resumed before a three-minute deadline lost 180 seconds. Both now retain 900 seconds with varying timer tolerance and both power policies. A separate two-hour replay spanning foreground changes, idle periods, exclusion and reading counted identical 1,200 seconds using 696 standard polls or 388 economy polls. These counts measure the simulated policy, not device energy. This Mac was on AC. Physical unplugged and thermal tests remain open.

185 regular tests, encrypted image, modes and smoke passed. The local universal DMG and ZIP passed version, signature, checksum and content checks. Native Apple silicon and translated x86_64 previews launched. Personal menu footprint was 21.0M native and 26.7M under Rosetta. No tag or installation.

### Dashboard keyboard navigation

183 regular tests, encrypted image, mode checks, smoke, universal build and native runtime passed locally. After swift build, run python3 scripts/check-keyboard.py to exercise real AppKit key equivalents within isolated debug windows. Verified day, week, month, year, previous, next, today and guide presentation in English and Portuguese on Overview and Professional Timesheet. Reviewed light and dark layouts. Updated focus outlines and scoped full screen changes to the originating window. Full keyboard traversal, hardware keyboard layouts, focus appearance and spoken VoiceOver remain open.

### Task IDs from the browser

Local smoke passed on the shared popup and all three generated Chromium packages. Synthetic tabs cover 17 path formats from 13 services, repeated clicks, length limits, private or unknown flags, unsupported pages and zero outgoing commands on suggestion. Reviewed paired popup layouts in Portuguese and English in WebKit. Universal build and arm64 runtime passed. Real browser installation and end-to-end testing with service accounts remain open. GitHub completed the calendar follow-up change (5843437).

### Client payment links

183 regular tests and the encrypted image test passed in local temporary stores. Checked changed balances, different invoices, paid and partial states, malformed and duplicate links and an inert preview. Reviewed the attachment form in Portuguese and English. Mode isolation, smoke, universal build and arm64 runtime passed. No real URLs opened, payment requests sent or accounts connected. Settlement remains manual.

### Category reminders and menu work

182 regular tests plus the encrypted image test passed locally. Mode isolation, smoke, universal build and native runtime passed. A release benchmark on 5,000 synthetic sessions measured medians of 17.19 ms for a full report, 5.94 ms for the compact chart and 5.46 ms without hourly buckets. These are local timings, not battery measurements. Covered exclusions, manual changes and a live checkpoint beyond the first five rows.

### Stability, accessible controls and chart alternatives

Ran all 185 tests together in Release with a temporary encrypted APFS image and both optional benchmarks on 5843437. The million-session comparison matched the reference, with a 635 ms median versus 2.67 s. A one-app dashboard filter took 194 ms versus 2.65 s loading everything. Single-day comparisons of 500 rows took 0.33–0.35 ms. The compact menu took 5.91 ms on 5,000 synthetic sessions and 6.20 ms with a plot. Upgrade fixtures and recovery tests passed. Mode checks now exercise twelve simulated eight-hour sleep cycles, reordered lock, screen and user events, power-saving and normal sampling, foreground re-entry after input and timer closure. Both histories matched exactly. A physical sleep and wake cycle on other OS versions remains a device check.

The latest debug build passed 182 ordinary tests, one encrypted image test, smoke checks and mode checks. A local accessibility sweep covered the initial narrow views of 25 Personal and 20 Professional pages in two languages. 5,466 instances of the checked controls had names or associated labels. Verified combined activity values and readable transitions after the first inspection found missing values. This does not cover all modal states, offscreen content, focus order or spoken VoiceOver. Scripts now accept a separate package output directory. The test DMG and ZIP passed verification and both architectures launched using isolated data. Native Personal, Professional and dual menu footprints measured 21.4, 21.5 and 21.1 MiB. Under Rosetta they were 26.3, 26.8 and 28.2 MiB. The translated Personal process exceeded the 25 MB goal. Native Intel remains unverified.

GitHub passed ab1531e and 3c1b2b7. The concurrency group kept the active build running and superseded the pending a6b3b7d with 5843437. These changes have no new tag or installation.

### Optional post-meeting coaching

182 regular tests plus the encrypted image test passed, with universal build and arm64 runtime verification. Confirmed synthetic event boundaries, short meetings, back-to-back suppression and per-day prompt limits. Reviewed the narrow PT-BR and English calendar selection using a mock list. No real calendar authorization, lookup or notification. GitHub reported no runner for 9ee1f1c. The 3c1b2b7 run containing those changes passed Swift tests, smoke and mode isolation and is still packaging.

### Manual timer integrations

181 regular tests plus the encrypted image test, smoke, mode checks, universal build and arm64 runtime passed. Tested project selection, rejected names, event filtering, independent permissions and exact JSON fields. A temporary stand-in received a full 4096-byte input and a separate empty stream through the same pipe setup. Reviewed the narrow Professional settings panel in Portuguese and English. No real shortcuts were listed or run. Verification against the live Shortcuts app is pending.

### Professional report schedules and build queue

180 regular tests plus the encrypted image test, smoke, mode checks, universal build and arm64 runtime passed locally. Temporary stores and directories covered project changes, scope, missing and replaced folders, conflicts, wrong Mac, active timers, replays, empty periods, midnight splitting, revocation, clear history and a week containing a 23-hour day. Reviewed the narrow panel in both languages. No real folder was authorized. A multi-day background soak is pending.

GitHub confirmed no hosted Mac was assigned to 4b813bf. Main pushes now share a [concurrency group](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency). The active build can finish while the latest pending main build supersedes older waiting ones. Each version tag and pull request still has a unique group. Local YAML parsing passed. Hosted queue behavior needs observation.

### Chromium timer and resource comparison

178 regular tests, universal build and arm64 runtime passed. Smoke coverage includes mocked HTTP, private and internal tabs, origin validation, timer-only native framing, three separate package builds and setup/removal with a temporary home and helper. Portuguese and English timer popups reviewed using nonpersistent WebKit with a mock grant. No live browser registration. GitHub passed 27b6366. The 2605862 job expired unassigned per the runner capacity annotation. Newer pushes include these changes.

Measured two arm64 release builds before and after isolating menu icon updates, one 125-second sample for each condition with eight synthetic app changes. CPU is process CPU time as a percentage of one core, measured at centisecond resolution. Memory is physical footprint in MiB from vmmap at the end of each sample. The preview used a temporary home and synthetic data with the default icon. Dashboard tests exercise updates with the window behind other work. Concurrent system activity varies.

| Mode | Menu CPU before → after | Menu MiB before → after | Dashboard CPU before → after | Dashboard MiB before → after |
| --- | --- | --- | --- | --- |
| Personal | 0.240 → 0.024% | 21.4 → 21.4 | 0.496 → 0.432% | 69.2 → 65.7 |
| Professional | 0.200 → 0.016% | 21.6 → 20.9 | 0.472 → 0.288% | 64.5 → 64.0 |
| Both | 0.168 → 0.032% | 21.6 → 21.6 | 0.528 → 0.312% | 65.2 → 64.8 |

All three final background means were under 0.1%. Final footprints met the 25, 30 and 40 MB mode targets and 100 MB dashboard target even after conversion to decimal MB. These runs do not estimate battery life or cover live window sampling, every optional integration, peak memory, long-term drift or active dashboard interaction.

### Signed Professional reviews

178 regular tests plus a temporary encrypted image passed. Coverage includes changed signatures, the wrong recipient, expiry, request substitution, revocation, re-authorization, restore and Personal isolation. Browser, CLI, MCP and mode checks passed. Universal build and arm64 runtime checks passed. Checked the signed panel in Portuguese and English at two widths with temporary public keys. Keychain creation and deletion on real accounts and a two-Mac exchange still need a controlled test.

### Personal coach and menu redraws

177 regular tests plus the encrypted image test and mode checks passed. Verified per-day outcomes, retention, recovery, a one-hour cooldown, opt-in limits, topic suppression and days off with synthetic data. Reviewed a narrow coaching screen in Portuguese and English. No real notifications were requested or sent. The menu icon now observes pause and schedule changes separately from the live readout. Mode tests cover both transitions. The first pair of 125-second Personal menu runs with eight synthetic switches measured 0.240% CPU before and 0.024% after, with final footprints of 21.4 MiB in both runs. More runs are underway. GitHub confirmed the standalone b1df6b0 runner timed out before allocation.

### Personal activity suggestions and review

176 regular tests plus the encrypted image test passed locally. Checked explicit selection, excluded and private activity, purpose overrides, mixed categories, minimum tag weight, redaction, text contents, note duration and mode isolation. Reviewed Portuguese and English activity cards in narrow windows. The first 125-second synthetic Personal menu run measured 0.24% CPU with eight transitions and 20.8–21.4 MiB footprint. This exceeds the CPU goal and is under investigation.

### Sustained preview diagnostics

Added scripts/profile-runtime.py for the menu and dashboard in Personal, Professional and both modes. The isolated preview simulates a foreground change every 15 seconds through the monitor and refreshes the selected dashboard. 175 regular tests, mode checks and a local universal build passed. Measurement is in progress. GitHub passed the activity drafts through 22d53b0.

### Independent Safari and Firefox task controls

175 regular tests plus the optional encrypted image test, smoke suite and isolated mode check passed locally. Exercised native start, other-browser stop refusal, manual timer protection, fresh command validation and revocation. Simulated private, unknown and local tabs in JavaScript, checked the fields on both commands and exercised Firefox helper framing with random test keys. Reviewed Portuguese and English settings and popup layouts. The earlier statement build passed universal compilation and arm64 startup checks (20.8–22.0 MB menu and 55.3–56.8 MB dashboard). GitHub passed the calendar commit. Signed browser installation and live delivery remain unverified.

### Client dashboards and invoice files

174 regular tests and the opt-in encrypted image test passed locally. Checked partial payments, date selection, exact totals, CSV quoting, sample exclusion, client isolation, malformed headers, formula-like customer names, project hiding and HTML escaping. Reviewed synthetic statements in Portuguese and English, rendered the HTML at 440 and 660 points in non-persistent WebKit. The staffing build passed universal compilation and arm64 runtime checks (20.5–21.6 MB menu, 55.6–57.3 MB dashboard). GitHub verified 56317fb. Real accounting accounts, payment processing and hosting remain untested.

### Weekly staffing and utilization

172 regular tests and the optional encrypted image test passed locally along with smoke and mode checks. Verified parallel schedules for different assignees, leave, a week spanning two years, utilization, overbooking, invalid dates, approved file import, clear and retention preview, rollback and archive restore. Reviewed the narrow Portuguese and English capacity panels. GitHub passed the changes through 9ec963e. Newer jobs are queued. Legacy review files remain unauthenticated.

### Professional activity drafts

171 regular tests and the opt-in encrypted image test passed locally. Verified project precedence, private and ignored exclusions, clipping around logged work, 28-day project evidence, unknown projects, cutoff checks and rollback of stale or partly invalid batches. Reviewed narrow Portuguese and English layouts. The calendar build passed universal compilation and isolated arm64 startup (20.5–21.2 MB menu, 55.8–58.0 MB dashboard). GitHub confirmed that the standalone b682045 job could not get a runner. Two later builds already passed its compilation step.

### Professional task calendar

170 regular tests plus the optional encrypted image test passed locally. Verified January 31 → February 29 → March 31 recurrence, midnight clipping, a rejected overlapping series without partial writes, individual moves, deleting future repeats, backup round trips, mode isolation and deliberate conversion into non-billable work. Smoke and mode checks passed. Reviewed the narrow calendar with synthetic records in Portuguese and English. Universal and hosted checks are pending.

### Integration audit and permission center

169 regular tests plus the optional encrypted image test passed locally. Smoke tests verified four MCP tool log entries without arguments, URLs or results, API scope checks and browser handling. The isolated mode check revoked a browser grant in Professional without changing Personal. Tested the 100-event cap, revocation and independent log retention. Reviewed narrow Portuguese and English settings. The previous records build passed universal compilation and arm64 preview checks (20.7–21.4 MB menu and 55.5–57.4 MB dashboard). Remote verification is still pending for the latest commits.

### Open records and Mac transfer

168 regular tests and the opt-in encrypted disk image test passed locally. The smoke suite and mode checks passed. Verified synthetic exports, secret exclusion, protected records, Personal and Professional transfers, delivery into a second store, rejected truncation, changed staging files, mode mismatch, rollback and a pause on arrival. Reviewed Storage in both languages. Two physical Macs remain untested. GitHub checks for the compiler fix and these additions are pending.

### Runner compatibility

The GitHub Swift compiler inferred GRDB statement arguments for the migration table list in 7f1b291. The list is now explicitly typed. The local universal app had passed arm64 checks at 20.7–21.2 MB in the menu and 55.4–56.7 MB in the dashboard. Remote confirmation is pending. The earlier standalone CLI run expired waiting for a hosted runner. Its descendants f50715e and 9b8b9ad passed on GitHub.

### Portable databases and encrypted images

166 regular tests and one opt-in encrypted image test passed locally with two optional benchmarks skipped. Created an actual temporary APFS sparse bundle on this Mac, migrated synthetic data, ejected it, refused the missing volume and a wrong password, unlocked and verified the file, ejected again and recovered the previous store. Covered both modes, mismatched databases and occupied paths. Mode checks and CLI, browser and MCP smoke tests passed. Reviewed Storage in Portuguese and English. No installed data moved. The previous retention build passed universal compilation and arm64 preview checks (20.5–21.8 MB menu and 55.7–56.2 MB dashboard).

### Fine-grained retention

164 regular tests passed on the Mac. Verified preview against committed cleanup across both modes, partial intervals, category and app precedence, field-only removal, rejected malformed rules and transactional rollback. Reviewed Portuguese and English Data panels and corrected light-mode menu contrast. No cleanup ran against installed data.

### Community template library

163 regular tests passed. File checks compare six published templates with the app’s export, reject extra card fields and oversized row counts, and verify narrow placement. Reviewed Presets and Reports in Portuguese and English. Corrected the Community menu contrast in light mode and clarified masking on share cards.

### Markdown notes and Raycast

162 regular tests passed locally, including selected notes, sealed capsules, embedded Markdown fences and two successive exports in a temporary folder. Reviewed the Portuguese and English previews and corrected contrast. Mode checks validated date navigation across a clock change and rejected unsupported paths and mode overrides. All six shell scripts passed syntax checks. Live Raycast and Obsidian installations were not used. The previous CLI build passed universal compilation and arm64 preview checks (21.0–21.5 MB menu and 54.8–55.9 MB dashboard).

### Scoped desktop API

161 regular tests passed locally. The isolated mode script verifies grant cleanup. The CLI smoke test exercises a real debug helper on temporary synthetic files, including rejected filters, missing Professional database, audit, revocation and all output formats. Reviewed Integrations at narrow width in both languages. These grants apply to the helper and do not restrict filesystem access. MCP retains its independent permission.

### Mac voice and search

160 regular tests and isolated mode checks passed. Tested the selected search routes, cross-mode denial, revocation on privacy changes and disabling a mode, and a 23-hour yesterday. Reviewed narrow Privacy settings in Portuguese and English. The universal app contains seven shortcut templates and Portuguese phrase translations. The arm64 preview passed for both modes. Live Siri invocation and system Spotlight delivery remain unverified.

### Encrypted Mac folder sync

The 160 regular tests passed on temporary stores including wrong-password preservation and device-specific removal. Reviewed Storage in both languages. The preceding technology build passed universal compilation and arm64 synthetic runtime checks (20.6–21.2 MB menu and 55.4–57.0 MB dashboard physical footprint). A real iCloud Drive account, download conflicts and propagation between two Macs remain untested.

### Personal technology costs

160 regular tests passed locally, with two optional benchmarks skipped. Temporary stores covered dated renewal prices, leap years, purchase dates, retained hours, partial visits, filtered simulations, duplicate rejection, mode isolation and full encrypted restore. Reviewed the lab and spending views at narrow widths in Portuguese and English. The Mac hourly estimate uses retained Personal hours on this timeline, without device attribution.

### Themes and profiles

158 regular tests passed with two optional benchmarks skipped. Tested overnight schedules, invalid times, optional style fields and aligned chart bins across measures. Reviewed compact light and dark theme previews, focus line chart and profile settings in PT-BR and English. Alternate app icons affect the running process and in-app mark only. The layout build passed local universal compilation and arm64 runtime scenarios. GitHub completed the inventory job.

### Free placement

157 regular tests passed with optional benchmarks skipped. Checked normal and free placement, collision handling at five widths, duplicate and out-of-bounds tiles, large input rejection and presentation-only JSON. Reviewed the editor in Portuguese and English and actual narrow and wide canvases. The rules build passed local universal compilation and arm64 runtime checks. Inventory and rules passed the test steps on GitHub and entered packaging.

### Personal rules

156 regular tests and mode isolation passed. Tested exclusion and timer guards, category thresholds, matching displays, meeting signals, schedule cutoffs, no replay after corrections, mode-specific summaries and expiry. Reviewed PT-BR and English controls. Shortcut execution, real calls, notification delivery and hardware displays were not exercised. The preceding inventory build passed local universal and arm64 runtime checks. GitHub's inventory job passed tests and entered packaging. The original Ask job failed to acquire a runner.

### Mac inventory

154 regular tests plus mode and extension smoke checks passed locally. Tested synthetic temporary bundles including copies, symlinks, nested apps and macOS category declarations. Checked billing, observation and retention cutoffs, switches between tools, Professional isolation and erasure. Reviewed narrow PT-BR and English previews. Real-device inventory and startup events were not sampled. GitHub completed the Practice build.

### Week drafts

151 regular tests passed locally, two benchmarks skipped. Mode isolation checks passed. Reviewed narrow Portuguese draft editing and English priority selection. Verified day-off exclusions, existing blocks, historical peaks, first openings and nonexistent local hours. The weekly brief passed local universal compilation and arm64 runtime scenarios.

### Weekly brief and sequences

150 regular tests passed locally. Reviewed both languages in narrow windows. Tested sparse and paired days, exclusion boundaries, two-day leaders, exact context permission switches and manual choices. The calendar controls job passed on GitHub, including the previous Professional changes whose original job expired before acquiring a runner.

### Ask follow-ups

148 regular tests passed locally, two optional benchmarks skipped. Verified PT-BR and English rankings at 848 × 650, context changes, leap dates, privacy filters, calendar intervals and clipped evidence pagination. Practice passed universal compilation and arm64 menu, dashboard and MCP checks. GitHub completed the journal and weekly plan jobs.

### Practice

Implemented quarterly and yearly targets, cumulative steps, learning and hobby lists, scheduling, manual and app credits and pace estimates. Verified 146 regular tests including calendar resets, overlapping and additive practice, ignored apps, forecasts that skip scheduled rest, privacy and backup coverage. Reviewed narrow PT-BR and English cards. The previous local build passed universal compilation and arm64 runtime checks. GitHub's journal and weekly builds passed the test steps and entered packaging.

### Day controls and list access

Precise per-mode pause until a local date and time. Personal Week can explicitly read selected Apple Reminders lists and propose a recurring time block for review. Professional Tasks can start timers for current events, draft plans and refresh unlogged intervals from a one-day snapshot. Reviewed local synthetic screens, 145 regular tests, two optional benchmarks skipped. No real EventKit data used. Live authorization, revocation, and menu sizing in the system bar remain manual checks. The preceding Professional build passed local universal compilation and arm64 runtime scenarios.

### Focus projects and task labels

Implemented temporary Professional project selection, running task edits, tags and teams, hour filters and opt-in CSV fields. 144 regular tests passed. Mode integration passed three consecutive runs, including a timer edited before and after a SQLite checkpoint and a separate simulated minute with 25 seconds attributed to a focus project. Verified idle splits, backups, migration and default export redaction. GitHub's query-only job expired before acquiring a runner. Its descendant 76ae535 passed.

### Weeks and time off

Weekly plan and previous-week review, optional recap and scheduled Personal rest periods. Verified 143 regular tests and reviewed narrow PT-BR and English previews. Cases include clipping at the current time, sessions spanning multiple days, short and long weeks, invalid overlaps, backup restore and mode isolation. The journal build passed local universal compilation and arm64 MCP and runtime scenarios. GitHub completed the responsive layout build. Live notification delivery remains a manual check.

### Personal journal

Desktop 3.1 scope implemented. Personal-only journal migration with optimistic edits, full backup verification, restore rollback and retention preview. 141 regular tests passed with two benchmarks skipped, including gaps, redaction, sealed capsules, earliest matches, duplicate drafts, comparisons on clock changes and dismissible returns. Reviewed compact PT-BR and English day, library, search, phase, timeline and empty previews. Capsule dates use the system clock. Opening is a presentation feature, not a security boundary.

### Window layout

The dashboard adapts down to 848 × 650 and shows the busiest hours alongside apps and categories at 1,390 points and above. Reviewed compact PT-BR settings, daily review, overview and Professional tasks and wide English overview using synthetic data. The activity chart exposes per-category values. Full VoiceOver traversal remains a manual check. The preceding battery and query build passed universal compilation, arm64 MCP and five runtime scenarios. Synthetic physical footprints at three seconds were 21.1–21.8M for menus and 49.2–49.5M for dashboards.

### Query cost and power

Dashboard filter selection now runs before decoding, checks cancellation during the read and skips unrelated settings and business data. Standalone pages avoid building an unused report. A local debug benchmark on a synthetic million-session history measured the median filtered read at 346 ms versus 5,114 ms for the old path, with identical sessions. For 5,000 visits the menu snapshot measured 15.3 ms versus 41.4 ms for a full report. These are component timings, not end-to-end UI latency. The power policy reuses the monitor cycle and preserves immediate foreground events. 136 regular tests and the mode checks passed. The two optional benchmarks ran separately. Measurements on a real unplugged Mac and extended idle profiling remain open.

### Storage

Added bounded database size readings and a preview of retention impact. Daily cleanup uses one transaction with bulk deletes and clips instead of decoding and deleting old sessions one at a time. Verified rollback with a simulated write failure, retained IDs and clipped times, separate Personal and Professional previews, mode-local readings and deletion on clearing history. Reviewed the narrow Data preview. 133 regular tests passed with two benchmarks skipped. Split the family ranking expression after Xcode 26.3 timed out in CI.

### Menu and floating panel

Per-mode menu metrics, controls, top app count, pinned actions, floating layouts and timer choices are configurable from General settings. Active work timers remain reachable. The 131 regular tests passed. Reviewed the isolated options and pinned menu previews. Live panel resizing with multiple displays is pending.

### Mac widget

Summary sharing is opt-in and gated by a team-signed App Group. The existing focus widget remains independent. Tested expiration, corruption, three-field payload, repeated deletion and ad hoc rejection. The 131 regular Swift tests, mode isolation, MCP and browser smoke tests passed. Verified universal build and runtime previews and type-checked both widget configurations. End-to-end App Group access and WidgetKit refresh on signed hardware remain open. GitHub verification succeeded through 73395c5.

### Categories and purpose

Category hierarchy, product families, explicit interval purposes, domain breakdown, recent apps and weekly coverage are in place. 130 regular tests passed with two benchmarks skipped. Verified migration without losing old intervals, family boundaries, three-way precedence, domain exclusions, active time totals, first retained activity, rolling checkpoints, sync and MCP redaction, full restore and clear history. Reviewed the category view and both editor and recent-app previews using test data. The new-app list uses Finder addition dates, which cannot reliably establish installation dates. Real installation scanning and live browser permissions have not been exercised.

### Professional billing

Added complete unbilled entries grouped by project, partial payments and all-date client statements grouped separately by workspace and currency. The 128 tests including both synthetic benchmarks passed. Tested exact PT-BR and English decimal input, overpayments, duplicate and stale receipts, correction, old paid invoices without a payment date, lock protection, backup and Personal/MCP isolation. The 5,000-session compact menu median was 18.5 ms in a local test build. The comparison of 182,500 sessions took 121 ms versus 858 ms for the reference calculation. Reviewed synthetic narrow previews of the billing screen and the PNG generated by Wrapped. Real payments and external sharing remain outside this flow.

### Wrapped and Memories

Wrapped compares weeks, months, quarters and years. The preview card only contains aggregates and dates. Memories adds a year-by-year timeline. 124 regular tests passed with two benchmarks skipped. Verified calendar boundaries, leap years, partial periods, habit rest days, changes in recorded apps and missing historical data. The universal build with Day map passed all five menu and dashboard runtime previews plus MCP on arm64.

### Day map

Daily review adds a clock, category radar, hourly transition detail and a 28-day focus calendar. Verified 123 regular tests, including both repeated hours, 23-hour days, hidden apps, shared groups and empty maps. The universal build before this map passed with Personal, Professional and both menus, both dashboard previews and MCP on arm64. Dual menu physical footprint was 21.9M after three seconds in preview.

### Well-being

Daily review includes short-visit peaks, optional wind-down time, quality, mood and energy. Reminders count recorded activity and reset after an idle gap. Tested 122 regular cases, with two opt-in benchmarks skipped. Checks cover midnight windows, privacy exclusions, reminders, short gaps, context splits, deletion and retention. Rendered both languages in an isolated preview. Real notification delivery needs manual verification with consent.

### Local insights

Patterns in My routine now estimates remaining use from matching weekdays, ranks focus hours, compares paired days, suggests recurring focus blocks and relates habit completion to first use and interruptions. Ask Chrona supports matched periods including three months ago. The 118 regular tests include sparse history, unequal months, habit groups, feedback and scheduling conflicts. Two opt-in benchmarks were skipped. Reviewed narrow previews in both languages.

### Desktop

See [desktop queue and feature guide](DESKTOP.md). The Personal 2.5 scope covers recurring plans, actual time and gaps, manual habits, rest dates, streaks, weekly completion, long-term hour targets, daily category budgets, flexible goals and challenge lengths. Professional now has untitled and repeat timers, menu actions, post-timer idle review and direct timesheet entry. Application categories include system panels, specific Windows products and confidence labels.

December 28 checks used isolated test stores and temporary preferences. 115 regular Swift tests passed, with both optional benchmarks excluded. Coverage includes short and long clock-change days, overlap and rest rules, encrypted backup, older imports, mode boundaries and atomic idle trimming for saved, stale and invoiced timers. The lifecycle test starts an untitled timer, detects an idle interval across a checkpoint and verifies two remaining entries. Browser and MCP checks passed. Reviewed small synthetic Personal and Professional windows. The universal build passed and the packaged arm64 app opened the menu, dashboard and MCP. The three-second dual-mode menu preview measured 21.4M physical memory without live tracking. CoreSimulator emitted a compatibility warning, unrelated to the macOS build. Desktop changes have not been installed over the user's app. Keep hardware and VoiceOver checks separate.

### Local builds

The packaged app now lives in `dist/.build.noindex/Chrona.app` to keep Spotlight focused on the installed copy. Archives and checksums remain in `dist/`. Verified the universal build, ZIP and DMG on macOS. The regular Swift tests passed with both optional benchmarks skipped.

## 2.4.0 · App categories, daily review and Professional planning

This release combines the category improvements, local questions, daily review, diagnostics and the Professional tools below. Personal and Professional keep their own histories and category choices. See the [changelog](../CHANGELOG.md#240) for the release scope.

### Professional planning and reporting

[Planner](planner.png) and [Timesheet](timesheet.png) build on the Professional work ledger. See [Planning and billing](MODES.md#planning-and-billing) for task estimates, priorities, subtasks, recurrence, Calendar reconciliation, workspace and client filters, expenses, budgets, margins, invoices and file-based review. Timesheets use saved work only. The migration leaves previous entries non-billable. Creating an invoice rechecks entries and rates inside the write transaction. Full backups include the new records. Retention and clearing history keep plans and financial documents.

Workspaces group projects within one Professional store. They share access and settings. Reviewers can exchange daily totals and decisions in JSON, with no identity verification, automatic delivery or changes to local time. Separate workspace databases, authenticated team sharing, concurrent cross-device editing and external payments remain outside this implementation.

Both modes offer Ask Chrona with a bounded set of local questions in English and Brazilian Portuguese. Queries use SQLite aggregates. Review categories can suggest a manual correction from another version of the same product and bundle namespace after normal metadata and catalog lookup. Conflicting choices, ignored apps and web apps are excluded. The user reviews the result. Planner, Timesheet and Ask Chrona skip full app-session report generation. Diagnostics samples process CPU, physical footprint, tracker activity, daily query latency and Mac battery status on demand for 3, 60 or 300 seconds.

Verification on December 27, 2026 used temporary databases. All 108 regular tests passed, including migration with existing timed work, calendar clipping, daylight saving, recurrence, invoice conflicts, backup validation, local questions and category learning. Both optional Release benchmarks passed. The one-million-session aggregate matched its reference, with five-run medians of 0.715 s and 2.405 s respectively. Menu preparation medians for 5,000 synthetic sessions were 5.98 ms for the compact snapshot and 25.68 ms for the full report. The lifecycle check also rendered and opened a multipage PDF in memory. Browser and MCP checks passed.

Local universal builds passed the menu, dashboard and MCP checks on arm64 and x86_64 via Rosetta. The DMG and ZIP passed signature, binary and checksum verification. Synthetic arm64 menu previews measured physical footprints of 21.2M Personal, 20.8M Professional and 21.4M dual three seconds after readiness. These exclude live collection. Xcode warned about an outdated CoreSimulator component while building for macOS.

Reviewed narrow English light and Portuguese dark previews and inspected native accessibility roles and values for workspace, client and project pickers and segmented controls. Spoken VoiceOver navigation, real Calendar grants, sustained unplugged energy use and physical Intel execution still need hardware checks. No live database, installed app, tag or release was changed.

The Xcode 26.3 runner could not type-check the original review dialog in 109431b. Split duration formatting and decision controls into separate expressions for compatibility with that compiler. Local checks use Xcode 27.3.

### Professional tasks and daily review

[Tasks](tasks.png) adds a Professional-only SQLite ledger for timers and manual entries. It validates conflicts, corrects and deletes entries, clips durations by period and counts the intersection with saved app intervals once. Running tasks use the existing monitor cycle for checkpoints. See [Professional tasks](MODES.md#professional-tasks) for idle behavior, crash recovery, retention and backup boundaries.

[Daily review](daily-review.png) compares up to four active occurrences of the same weekday through the same local time, with at least two samples. It shows per-app changes, focus, short returns, goals and reversible review decisions. Search visible pages with ⌘K. The sidebar scrolls to the selected page, marks it with a check and exposes selection to accessibility clients.

Automatic classification prefers the macOS declaration and Spotlight category identifiers, followed by 455 catalog identifiers, 30 namespaces, app names and supported formats. Match versioned names and unlocalized bundle names. Leave conflicting Spotlight categories and mixed editor formats for review. Startup and restore revisit legacy Uncategorized entries and automatically managed apps. Older named categories stay fixed until the user opts back into automatic classification. Other Apps stays open for review and is excluded from specific coverage. [Review categories](category-review.png) supports manual choices alongside automatic suggestions in one transaction per mode.

Category follow-up on December 27, 2026. Verified 99 regular tests and both optional Release benchmarks. The comparison of one million synthetic sessions matched its reference in a median 0.622 s. Tests cover version suffixes, web app identity, matching bundle names, editor formats, manual persistence, stale choices and mode isolation. Reviewed synthetic English and Portuguese sheets. Mode lifecycle, MCP, browser, universal build and isolated runtime checks passed on arm64 and under Rosetta. Xcode reported an outdated CoreSimulator component during the successful Mac build. No live history, mobile app or installed release was changed.

The menu reads only IDs, app identifiers and timestamps. The snapshot retains hourly totals, focus, break boundaries and up to six app totals. Chart points are built only on demand. Closing apps evicts icons. The idle polling interval changed from 4 to 8 seconds and from 10 to 15 seconds under power or thermal pressure. Foreground changes still trigger immediate sampling. Resuming in the same app can take longer to display, with the start backdated to interaction.

In an isolated Release benchmark with 5,000 synthetic sessions, nine runs gave median preparation times of 16.19 ms for the full report, 5.81 ms for the compact snapshot and 6.26 ms with chart data. Totals, focus, hourly values and chart bins matched. These are preparation times, excluding UI rendering.

Verification on December 27, 2026 used temporary stores. All 96 regular Swift tests and both opt-in benchmarks passed. The million-session aggregate matched its reference, with medians of 0.696 s and 2.434 s respectively. Mode lifecycle checks covered timer exclusivity, pause and checkpoint replacement. MCP, browser and universal build checks passed. Checked narrow English light and pt-BR dark previews. The arm64 and Rosetta app passed menu, dashboard and MCP startup checks. The three-second arm64 menu footprints were 21.0M Personal, 20.6M Professional and 21.5M dual. These synthetic previews omit live collection. Sustained energy, CPU, physical Intel and spoken VoiceOver remain unverified. The existing installation was untouched.

### App categories

Expanded the catalog to 248 exact bundle identifiers and 10 product namespaces. New apps use the catalog, validated `LSApplicationCategoryType`, local Spotlight category identifiers and conservative name matches. Conflicting indexed categories stay unresolved. The [review sheet](category-review.png) offers changes for existing Uncategorized entries because older stores cannot distinguish explicit and automatic choices. Only the selected mode’s category column changes. A concurrent category change cancels the entire batch. No schema change or network service is required.

On December 27, 2026, the synthetic 12-app regression fixture went from 3 categorized apps and 30% of 100 seconds to 10 apps and 90% after applying seven suggestions. Two fictional apps remained unknown. This measures that fixture only. The application list shows coverage for the current selection. Tests cover synthetic bundle metadata, simulated Spotlight values, missing and ambiguous matches, mode isolation, stale reviews, preserved rules, session totals and reopening temporary databases. Reviewed the narrow Portuguese list and the English light and Portuguese dark sheets using synthetic previews. Coverage across third-party installations and live Spotlight index availability remain unmeasured.

All 88 regular Swift tests, browser and MCP smoke checks, mode isolation and the universal macOS build passed locally. The separate million-session comparison benchmark matched the reference totals and categories, with a five-run median of 0.661 s for the aggregate and 2.386 s for the reference. The built app passed synthetic menu, dashboard and MCP checks on arm64 and x86_64 via Rosetta. Native Intel remains untested. Xcode reported an outdated CoreSimulator framework, which did not block macOS checks. No mobile tests or release publication were part of this change.

## 2.3.0 · Studio and Personal expansion

See [Studio](STUDIO.md) for capabilities, assumptions, privacy boundaries and screenshots, and [Companions](../Companions/README.md) for device setup. Added ten visualizations, attention and projection tools, local experiments, license costs, memories and balance challenges. Added focus rounds, interactive widget rounds, configurable dashboards, masked and mobile exports, optional editor and device context, session explorer, private rules, per-app vault and dashboard lock. Added iOS and watchOS source targets with opt-in summary transfer and Handoff. This combines the 2.3 milestone and the newly requested expansion. Continue separately with the Professional task and billing roadmap. Keep earlier local user installations unchanged until asked to upgrade.

Local evidence on Apple Silicon for this release candidate on December 26, 2026:
- 84 standard tests plus the opt-in comparison benchmark passed. Migration preserves 2.2 sessions. Private rules, context splits, masking, vault selection, backups, day boundaries, experiment windows, renewal dates and portable summary validation are covered. Synthetic lifecycle, MCP and browser suites passed. The million-row aggregate matched the reference and took a median 0.628 s against 2.309 s for the reference.
- Inspected synthetic bilingual previews, generated all ten Atlas views, and checked six 2,880-pixel PNG exports with masked names. Verified the local DMG, ZIP, checksums, signatures, bundle versions and matching universal binaries. The packaged arm64 previews and four MCP tools passed. Physical footprint three seconds after menu data readiness was 20.2M Personal, 20.7M Professional and 21.1M dual. These previews omit live capture.
- Built unsigned Release iOS with its embedded watchOS companion. This Mac has SDKs but no installed simulator runtimes or distribution signing setup. Device runtime, WatchConnectivity delivery, Apple Handoff, live AX document access, OS integration permissions, notification delivery, Spotlight indexing, widget activation and live battery performance still need hardware checks. Mobile targets are outside the Mac download. The public Mac build is ad hoc signed without notarization. Intel slices are verified statically.

## 2.2.0 · Personal and Professional

[Chrona 2.2.0](https://github.com/thiagomiranda3/Chrona/releases/tag/v2.2.0) shipped on December 26, 2026 at `0207b486871cab66dab3a468552b71beb2f76fa3`. The [main build](https://github.com/thiagomiranda3/Chrona/actions/runs/51997955000) and [release workflow](https://github.com/thiagomiranda3/Chrona/actions/runs/51998226056) passed. Downloaded all three files anonymously. The GitHub digests and SHA256SUMS matched. The read-only DMG and ZIP passed signature and version checks with matching universal app, widget, Safari extension and MCP helper. The downloaded arm64 app passed menu and dashboard previews and the four-tool MCP handshake. Intel slices were inspected without executing them.

Combined the 2.1 and 2.2 milestones. See [MODES.md](MODES.md) for upgrade behavior, limits of isolation and synthetic screenshots. One observer and timer feed distinct tracking engines. Settings, stores, pauses, schedules, context policies, consent and backup destinations are independent. Management, menu controls and dashboard windows support either mode or both. Professional includes project and client breakdowns and editable rates. Earlier Personal projects remain available for inspection. The local installation was left on 2.0.0.

72 standard Swift tests passed. The separate release benchmark with one million synthetic sessions matched totals and categories. The full comparison took a median 0.649 s versus 2.186 s for the reference over five runs. MCP and browser smoke checks passed. The debug lifecycle exercise covers opt-in creation, foreground session identity, UI selection, individual and shared pauses, MCP revocation, disabling and reopening. A synthetic timer callback one second late originally overcounted a 30-second session. The corrected test now saves exactly 30 seconds. Reviewed synthetic screens in Portuguese and English, light and dark.

The public build’s synthetic menu preview measured 20.7M Personal, 21.5M Professional and 21.6M dual physical footprint three seconds after readiness on Apple Silicon. The locally packaged dual preview with split menus enabled measured 22.5M after 5, 65 and 125 seconds. Previews use temporary databases and no live capture. Check prolonged usage, physical lock and wake, permissions and both menu icons on a real session separately. No Developer ID or notarization was used.

Next milestone is 2.3, Personal focus sessions and well-being. The Professional task ledger, billing workflow, new integrations and optional team features are future milestones. Preserve the two-mode boundary in each one.

## After 2.0.0 · Review

Added an app and reason filter, recent and longest ordering, review progress and reversible decisions. A local SQLite table holds only session IDs. Edits reset decisions. Deletion, vault moves and history replacement remove markers. Session details explain the reason and use AppKit date controls with seconds. Exact durations include milliseconds. Half-open range labels handle fractional seconds around midnight.

Reviewed dark pt-BR and light English layouts for a narrow queue and a 250 ms session using synthetic data. Tested the 2.0 schema upgrade, reopens, stale rows, edits, removal, vault movement, restoration, aggregate invariance and date boundaries in temporary databases. The 67 standard tests and MCP and browser smoke suites passed. The opt-in benchmark was skipped. A local universal build passed arm64 menu, dashboard and MCP runtime checks. These changes are on main following the 2.0.0 release.

## 2.0.0 released

[Chrona 2.0.0](https://github.com/thiagomiranda3/Chrona/releases/tag/v2.0.0) shipped on December 26, 2026 at `34f222bb8a687cb6ed912da805e6aaa4174de8ff`. The [main build](https://github.com/thiagomiranda3/Chrona/actions/runs/51957106887) and [release workflow](https://github.com/thiagomiranda3/Chrona/actions/runs/51958347457) passed. A fresh git archive also passed Swift tests, smoke suites, universal packaging and arm64 runtime checks.

Downloaded all three public assets anonymously. GitHub's latest release API reported v2.0.0 and all SHA-256 digests matched. Verified the read-only mounted DMG, application shortcut, ZIP, signatures, versions and exact matching arm64 and x86_64 binaries for the app, widget, Safari extension and helper.

| Public asset | SHA-256 |
| --- | --- |
| Chrona-2.0.0.dmg | `ff378108cdca94ebd9bfa0dc3f386cc4555db2921c99cfa28fe4e4e8a842f289` |
| Chrona-2.0.0.zip | `4e05590ad0b46c0d36b88634ee97c322f919a5c70137a05b0a20d28145bb5fb0` |

The public ZIP passed the arm64 synthetic menu, dashboard and four-tool MCP checks. Physical footprint after three seconds measured 20.3 MB and 54.3 MB for the two surfaces. These are preview samples, excluding monitoring. The one-million-session comparison benchmark passed with five-run median aggregate times of 0.345 ms for the latest day, 0.366 ms for the oldest day, 7.62 ms for 30 days and 683 ms for all 2,000 days.

Public signing is ad hoc. Follow up on Developer ID, notarization and the signed upgrade path when credentials are available. Live browser and audio signals, Keychain scheduling, cross-Mac cloud delivery, native Intel execution, VoiceOver and sustained energy remain device checks. No private browser, Keychain, cloud or signing permission was enabled for these tests.

## 2.0.0 verification notes

Added on-demand process and query diagnostics, release metadata verification, a Developer ID update path on quit and optional app and DMG notarization. Ad hoc releases retain manual installation. All 62 standard tests and both smoke suites passed. The optional benchmark passed separately. Verified that the update signature requirement rejects the local ad hoc build and that notarization without a signing identity fails before packaging. No Developer ID identity is available to validate a signed upgrade.

A first macOS 15 runner with Xcode 26.3 timed out type-checking the routine summary even though local Xcode built it. Split the view, simplified the strings and checked local compiler timings. Both the main and tag jobs then passed with Xcode 26.3.

## 1.5 and 2.0 data controls

Added encrypted daily backup jobs, Privacy Vault for completed intervals, and an opt-in encrypted 30-day shared folder with separate files per Mac. Storage shows a combined ranking with simultaneous time removed. See STORAGE.md for privacy boundaries. Tested verified archive movement, failed restore rollback, repeated imports, overlapping devices, empty replacement, invalid remote files and redaction using temporary stores. All 62 registered tests passed or skipped the opt-in benchmark. Reviewed synthetic narrow Portuguese Integrations, Review and Storage screens. Real Keychain and cloud accounts remain untouched.

## 1.4 tracking and review

Added opt-in front-process playback and possible call heuristics via Core Audio on 14.2+, a bounded default reading allowance with per-app rules taking priority, low-power sampling, IDE document folder mapping and a 30-day review list linking to the interval editor. Added the optional encrypted native browser relay. See BROWSERS.md for consent and distribution limits. The arm64 bundle includes the Safari extension. Swift tests (60 registered) and smoke checks passed, including synthetic private-tab, framing, focus, expiry and workspace cases. Live browser delivery, actual calls, helper-process media and screen reader testing still require hardware checks.

## 1.3 and 2.0 analytics

Explore includes 28-day Work Patterns and a weekday-matched reference, a weekly recap, Time Machine with reversible custom ranges and an interactive annual Chrona Wrapped. Calculations run on demand. Reviewed all four views in a narrow Portuguese preview using only fictional history. Live ranking uses the same snapshot clock as the menu total. The session context menu opens Timeline. Swift tests passed (57 registered, including the optional benchmark).

## 1.2 interface milestone

The menu shows a live total only while visible, a focus ring, session link, pause end and app ranking. The overview editor changes activity height and the number of app rows, including reset. Animations respect Reduce Motion. Verified synthetic narrow resized pt-BR dashboard and light English quick menu, the matching-session live clock test, regular Swift tests and MCP smoke suite. No new background timer was added.

## After 1.1.0

Release verification now mounts the DMG read-only, checks the installation shortcut, verifies signatures and versions in both archives, and compares each executable byte for byte. The public 1.0.0 files and a clean local 1.1.0 package passed. A deliberately mismatched 1.0.0 DMG and 1.1.0 ZIP with a valid combined manifest failed version verification.

Period comparison now matches elapsed seconds by default for an ongoing period when the prior period is long enough. Both cards show their cutoffs. Users can switch to the full prior period, choose a custom start or rank the absolute changes by app. Comparison aggregates contain app totals without retaining sessions. The baseline still uses one SQL aggregate per app.

Verified partial and complete comparisons, the app selector, and switching to the current week using fictional data. Narrow English and Brazilian Portuguese layouts were reviewed. The local build, 52 regular tests and four-tool MCP smoke suite passed. The optional one-million-session comparison benchmark passed separately. Median aggregate times were 0.35 ms for both the newest and oldest day, 7.50 ms for 30 days and 652 ms for all 2,000 days across five warm runs.

The [post-release main build](https://github.com/thiagomiranda3/Chrona/actions/runs/51949039572) at `5768113` passed. Downloaded its Actions artifact, verified both archives and ran the synthetic app and MCP handshake on both architectures. These comparison changes are in main, outside the 1.1.0 release.

## 1.1.0

[Released on December 26, 2026](https://github.com/thiagomiranda3/Chrona/releases/tag/v1.1.0) from `ba0ac33ef1b3ec19aead7154c5948d191de80617`. The [tag workflow](https://github.com/thiagomiranda3/Chrona/actions/runs/51948335780) verified and published the binaries. The separate push job for that same commit timed out waiting for a hosted runner before any step started. The latest release API returned 1.1.0. All three anonymous downloads matched their GitHub SHA-256 digests. The read-only DMG and ZIP passed signature and version checks and contained identical universal app, widget and helper binaries.

| Public asset | SHA-256 |
| --- | --- |
| Chrona-1.1.0.dmg | `6a0dfc0b8770d0b3daa363e85cc124b813237dd581e278340cdefef52d0416cb` |
| Chrona-1.1.0.zip | `1b6dd3ee2347b6d4ebcf48fc797df6fcc3ae0b375fdf3c4c80568540d0c46c39` |

The public ZIP passed the synthetic runtime checks on Apple Silicon and Intel via Rosetta, including the four-tool MCP handshake. After three seconds the preview used 20.7 MB physical footprint in menu mode and 53.3 MB with the dashboard on arm64. The x86_64 preview measured 26.4 and 62.9 MB. These samples exclude live monitoring. Signing remains ad hoc without Apple notarization.

Timeline now draws up to six lanes, including a combined lane when more than six apps were used. Hover lookup uses binary search on the visible sessions. The map is prepared on demand off the main thread, with cancellation. Duration totals and hit testing use the original clipped rows even when adjacent marks merge below drawing resolution. Tests exercise 10,000 short sessions, boundaries, gaps, reversed drags, zoom limits, deterministic ranks and the combined lane. The menu ranking opens a specific profile and the chart passes the selected time to Timeline.

Verified narrow dark pt-BR daily and empty previews, narrow light English weekly preview, 49 regular tests, the four-tool MCP smoke suite, universal packaging and packaged preview startup on arm64 and x86_64 via Rosetta. In isolated preview windows, forward and reverse drags narrowed six sessions to two, Reset restored all six and the accessibility increment action advanced from Notes to Safari. Synthetic navigation requests opened the matching app profile and 08:00–09:00 interval. Native Intel, spoken VoiceOver and sustained energy use remain to be checked.

## 1.0.0

[Published on December 26, 2026](https://github.com/thiagomiranda3/Chrona/releases/tag/v1.0.0) from `9a62c502e2bdc082e217744a362f48da4322d72e` on main. The [tag workflow](https://github.com/thiagomiranda3/Chrona/actions/runs/51944113976) passed both verification and publication. The GitHub latest release endpoint returned v1.0.0 with three assets. Anonymous downloads matched the SHA-256 manifest and GitHub digests. The read-only DMG and ZIP contained identical universal executables for Chrona, its widget and the MCP helper. Both app bundles passed strict ad hoc code signature verification.

| Public asset | SHA-256 |
| --- | --- |
| Chrona-1.0.0.dmg | `467e661cc94734360f5a88a09d6b15ee9ed82ab4c8891cecff9d6646b6f8d345` |
| Chrona-1.0.0.zip | `4babce4aa7cabf8e418377a29d38deb2ddb70fe007e2da200f086602b2deb742` |

The downloaded ZIP passed `scripts/test-runtime.py` on macOS 27.2.1, including synthetic menu and dashboard startup, MCP 1.0.0 initialization and the four-tool listing. After three seconds, the arm64 physical footprint was 20.1 MB for the menu and 52.5 MB for the dashboard. Rosetta measured 27.1 and 61.9 MB. A separate PDFKit check of the report writer with 48 fictional apps verified three readable pages, Portuguese labels and the first and last ranked rows.

For maintenance, review the download-artifact action pin. GitHub reported a Node 20 deprecation warning in the successful publish job. macOS runner capacity can delay main and tag checks independently.

### Pre-release checks

The local universal package passed archive checks, version, signature and architecture checks for the app, widget and MCP helper. The Swift suite passed 46 regular tests. The 47th test, an optional benchmark, passed separately. The MCP integration suite covered all four tools, consent, redaction and revocation. Synthetic previews covered narrow dark pt-BR reports, light English reports and an empty pt-BR period. CSV and JSON tests cover subsecond timestamps, quoting, spreadsheet cell escaping, replacing a file and empty output.

The release comparison benchmark used 1,000,000 synthetic sessions across 2,000 days. Five warm runs gave median SQL comparison times of 0.32 ms for the latest day, 0.36 ms for the oldest, 7.49 ms for 30 days and 649 ms for all dates. The reference calculation took 2.18 s for all dates. These are comparison queries, not full dashboard render times.

On macOS 27, the packaged preview and MCP handshake ran under arm64 and x86_64 via Rosetta. One synthetic preview run after three seconds measured 20.2 MB physical footprint in the menu process and 53.1 MB with the dashboard on arm64 (RSS 84.5 and 123.7 MiB). Rosetta measured 26.3 and 61.3 MB, respectively. The preview omits live tracking. Results do not establish steady-state power use, physical Intel compatibility or performance on macOS 14. Developer ID and notarization remain unavailable in public builds. Verify native permissions, VoiceOver and hardware transitions as described below. No existing installation or personal history was used for these checks.

Synthetic tests cover overlapping lock, display sleep and user switching signals, input after wake, a backward clock change and 1,200 foreground changes in two minutes. A checkpoint saved after 60 seconds with 40 seconds idle restored 20 seconds. A normal subsequent switch replaced that checkpoint with the full session. A crash can lose time since the last confirmed input checkpoint. Tracking pauses on a backward clock jump until local time catches up.

Clearing sessions preserves exclusions and settings. Transactional restore validates identities, references, intervals, goals and preferences before replacement. Old backups remain readable. New backups carry workdays and focus threshold. Restore revokes MCP access. The four-tool MCP smoke test passed with temporary histories including consent changes. Context samples now expire on pause, lock and permission changes. Exclusion checks include subdomains and trailing dots. Protected reminders omit usage details.

Idle recovery now backdates to the last input only if the same eligible app stayed in front. Resuming after a pause, lock or exclusion starts a new interval at observation time. A shortened idle limit takes effect immediately on the current app and does not trim a different app when switching. Regression tests reproduced all three failures on the earlier implementation. Verify actual sleep and unlock behavior on a separate Mac and check the accuracy of checkpoint recovery.

## 0.4.0

Insights separates context changes, quick returns and short sessions. A quick return requires an immediate A → B → A sequence with less than ten seconds away. Switching projects in B does not reset the clock. The profile links show which other apps were visited. Checked synthetic day, 30-day and first-use previews in narrow dark Portuguese and standard light English layouts. New tests cover gaps, group membership, split sessions, the ten-second threshold, deterministic peak hours and the aggregate MCP fields.

Insights now shows averages by weekday for ranges with multiple active days. Missing days are omitted from the average and the number of contributing days is shown beside each weekday. Work hours and break reminder eligibility use the same rule for overnight shifts. Synthetic previews covered a 30-day window in pt-BR and an incomplete week in English. Verified weekend rollover, split sessions and missing days in unit tests. Check overnight reminders with permissions on a dedicated test system.

Historical reads now bound the end-date scan and use a sparse index for sessions lasting 24 hours or more. A synthetic upgrade test preserves history and consent. The MCP smoke test also exercises read-only access without the new index. An isolated release build with one million fictional sessions took 1.9 ms for a full report on the oldest day versus 103 ms before. The full 2,000-day report still took roughly 3 seconds and the all-history summary rose from 0.59 to 0.65 seconds in that single comparison. These are observations from a local test, not guaranteed performance. Continue profiling memory and latency for large ranges.

Verified the local universal 0.4.0 archives, all four MCP tools and 35 regular Swift tests. Next, prioritize tracking accuracy around long idle periods, lock and wake. Measure background resource use, then profile long-report memory. Continue testing chart selection with keyboard and VoiceOver.

## 0.3.0

Application profiles show active time, share, session statistics, hourly peaks and direct transitions within the selected report. Open them from Applications or the overview context menu. App, tag and category filters now match only their own field. Added coverage for midnight, gaps, interval clipping and ambiguous filter names. Checked narrow dark pt-BR and standard light English synthetic previews.

The sliders beside Overview open a persistent section editor. The chart supports range selection and keyboard navigation, with calendar-aligned partial months. Gaps between hourly groups are visible in the timeline. Tests cover calendar alignment and forward and reverse selection. Visually checked the default and reordered layouts with fictional data. Verify pointer and VoiceOver behavior on a physical Mac.

The comparison panel now requests a SQLite summary only when displayed. In a local release build with 182,500 fictional sessions, the median of five warm annual comparisons fell from 391 ms to 106 ms. The most recent 500-session day fell from 1.08 ms to 0.27 ms. The oldest day still took 19 ms. Reproduce with the opt-in benchmark in README.md. These timings cover comparison queries, not overall UI latency or background power. The full report also reuses calendar boundaries and retains exact journey end times.

Locally verified 26 regular Swift tests and the opt-in benchmark, all four MCP tools, universal packaging, disk image integrity, checksums and ZIP signatures and architectures. The workflow now runs scripts/verify-release.sh before uploading. The first builds are still ad hoc signed.

Next, investigate historical query bounds and verify the new keyboard and drag interactions. Improve the explanation of trends and sparse periods before expanding optional integrations. See PLAN.md for the path to 1.0.

## 0.2.1

The tag job timed out before a hosted macOS runner was assigned. The public release uses the verified DMG, ZIP and manifest produced by the successful [main build](https://github.com/thiagomiranda3/Chrona/actions/runs/51864872899) on the identical commit. Published digests match. No tag changes or reruns are needed for 0.2.1.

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
