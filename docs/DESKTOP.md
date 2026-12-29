# Desktop delivery queue

The current scope is macOS. Keep the [Personal roadmap](PLAN.md#personal-after-240) and [implementation ledger](STATUS.md) in sync. Skip work requiring iPhone, iPad, Watch, TV or Vision Pro. Desktop widgets, Siri, Spotlight, Shortcuts and optional Mac integrations are in scope. Work through remaining items, then revisit measured reliability, accessibility, resource use and new workflow improvements.

## Windows programs on macOS

Applications combines sessions when a Windows executable name matches across known Wine or CrossOver identifiers. Open the app profile to see the contributing IDs. The Steam client, its web helper and the game have separate foreground time. A CrossOver label helps distinguish its wrapper from native Steam.

Grouping leaves original sessions and backups intact. Different manual rules can keep entries separate. Chrona cannot infer a missing game name from a generic Wine record. Files with identical names in different installations may appear together. Common generic installers and launchers stay separate when their wrappers differ.

### Controller input

In Personal → Settings → Privacy, enable **Count controller activity in games** if the idle timer cuts off play while using a gamepad. Check that the foreground game belongs to Games. The option starts off and applies only to Personal. Chrona checks the time since the last controller button or direction change during its normal idle checks. The controller must be visible to macOS. A held button or a controller handled exclusively by a compatibility layer may produce no new changes. The app-specific idle setting still applies. You can turn this off in the same panel or revoke it in the Permission center.

## Local questions

In Ask Chrona, ask “Top apps last week”, then “And yesterday?”, “And Safari?” or “All time”. Try an exact category name, a year, YYYY-MM-DD, or last 7, 30 or 90 days including today. Explicit subjects or dates replace just that part of the previous question. A comparison supplies its current period. This local grammar does not require a model. Up to five replies remain until you leave, clear, lock or change the app list. Recorded time excludes ignored and anonymous apps. Expand source records for clipped times, 25 visits per page.

## Weekly brief and sequences

In Personal → Ask Chrona, choose a goal, category or app. The local summary contrasts the last two complete weeks. Daily averages compare only weekdays recorded in both weeks, with a minimum of four pairs. A weekly target based on the two-week mean is editable before adding it. Activity summaries include days off. Goal enforcement can exclude them. Expand the source lists to check the records.

Sequences show up to four recurring three-app paths with gaps of at most five minutes and four recurring changes of leading app across adjacent days. Ignored and anonymous sessions break paths. Same-day paths count once per date. Ties and days with under ten minutes in the top app interrupt daily pairs.

The Personal session editor can suggest a purpose when a recorded focus label or developer signal matches and its switch remains enabled. Existing purposes win. Accept and save to change a record.

## Drafting a week

Personal → My routine → Week → Draft recurring blocks rotates selected priorities in order across available days. It ranks free quarter-hour starts by category minutes per hour on matching weekdays in the two preceding complete weeks. Ties favor the first opening. The selected week supplies days off and local clock changes. Edit names and times or remove days before saving. Saved blocks recur weekly until changed. No Calendar access or model is required.

## App inventory

Open App inventory in Personal and choose Scan apps. Chrona checks the system, local and user Applications folders and up to four nested levels outside packages. It skips hidden and linked items, private apps, ignored apps and bundles without an ID. Copies share one usage history. Choose Measure disk usage for estimated allocated bytes across copies, excluding separate app data. APFS sharing can distort the figure.

Compare by function, visits, allocated size or estimated cumulative cost from Personal lab. The Review list requires at least 30 days of history and excludes recently added apps when the directory date is known. It flags no recent use or at most two visits under 30 minutes combined. Shifts need 60 days of history and opposite changes of at least 30 minutes within the same category. Missing data can affect all of these comparisons. Nothing is uninstalled.

Track versions is off by default. It stores a local baseline of bundle IDs and versions and the last 250 first sightings and version changes. Launch notifications and subsequent inventory scans supply observations. No background folder polling. Detection dates are not proof of installation. Clear the log by disabling tracking or clearing history. The machine-specific log is omitted from portable backups and sync.

## Personal rules

Rules are off by default. Test each rule without triggering external effects, then save. The launch rule starts focus only on an eligible app launch with no running or held timer. Category breaks use daily accumulated visible time and require notifications. Meeting silence applies to Chrona notifications while a Meetings app is in front or the optional media signal detects two-way audio in the foreground. No system Focus settings change.

Use named layouts for external display connection and optional disconnection. Choose a day and hour for a local summary of the preceding seven complete days. Chrona prepares it on eligible use, retains the most recent one locally and offers text export. Changing the schedule clears the snapshot.

A Shortcut needs confirmation for its name and selected goal. Chrona uses the [Apple Shortcuts command line](https://support.apple.com/guide/shortcuts-mac/run-shortcuts-from-the-command-line-apd455c82f02/mac) with no input or activity history. Listing names is optional. A shortcut may have its own side effects. The first measurement establishes a baseline. Later threshold crossings fire at most once per period. Changing a pair requires confirmation. History replacement disables the grant.

## Customizing the overview

Select the sliders next to Overview. Use the standard list or turn on Free placement. Drag each tile or use its column, row, width and height controls. The miniature shows a reference desktop width. A smaller window may widen tiles to keep controls usable. Overlaps flow downwards. Add or remove individual panels from the component menu.

Presets save the canvas and chart selection. Import and export use bounded, validated JSON with presentation options only. Import replaces the current presentation. Named presets are unchanged.

## Themes, charts and Personal profiles

Choose Appearance in the overview editor. Preview seven themes and optionally schedule the second on local hours. Time windows can cross midnight. Choose gradient bars, solid bars or a line. Switch between activity, focus blocks and visits under one minute while keeping the chart's time axis. Layout files carry the visual settings.

Personal offers study, work, leisure and travel profiles. Apply one, undo the last switch or save the current layout, future timer durations and menu symbol. Profiles do not switch data stores or restart timers. The running app icon is shared. Menu symbols are per mode and retain pause and schedule indicators. Finder keeps the signed application icon.

## Personal technology costs

Open Personal → Lab to enter software prices, rate usefulness and record equipment or upgrades. Changes take effect at the next renewal on or after the entered date. The annual ledger includes purchases and renewals through today for the current year. Cost per hour uses retained time since purchase, across this Personal timeline for Mac hardware and within each app for software. Missing or deleted history can increase these estimates.

Simulate a reduction for selected subscriptions, set annual price growth and a yearly equipment budget and compare future calendar years. The simulation leaves saved rates untouched. Use one currency for all prices. Personal full backups include equipment and dated rates. Partial history sharing excludes them.

## Encrypted iCloud Drive folder

Each mode can select iCloud Drive in Settings → Storage. Use a private, downloaded folder with the same password on each Mac. Chrona checks the selected location using [FileManager](https://developer.apple.com/documentation/foundation/filemanager/isubiquitousitem(at:)). A shared folder also works without iCloud. macOS manages delivery. The device-only Keychain stores the password. Every 30 minutes this Mac publishes its own encrypted window of 30 days of app names, identifiers and times. The combined summary stays read-only. Local time wins overlaps, then stable device ID. Projects, purposes, domain names, equipment and notes stay out.

Chrona requests unavailable downloads and skips unreadable or conflicted peers. Local conflicts or a failed password check stop replacement. Resolve versions in Finder, then run again. Disable stops future jobs and removes the password. Disable and delete also attempts to remove only this mode’s verified file for this Mac. Check the folder if removal fails. Other Macs and provider recovery copies may retain data. Revoke on each Mac.

## Siri and Spotlight

Settings → Privacy has separate grants for spoken totals and starting a 25-minute focus timer in the selected menu mode. Ask “How much time today in Chrona”, “How much time yesterday in Chrona”, “How much time this week in Chrona” or “Start focus in Chrona”. The new [spoken shortcuts](https://developer.apple.com/documentation/appintents/providesdialog) include private time in totals, require unprotected dashboards and leave existing timers intact. The earlier Shortcuts total keeps its separate grant.

Choose individual dashboard pages or application names in Searchable links. [Spotlight](https://developer.apple.com/documentation/corespotlight/cssearchableindex) receives the mode, selected titles and opaque links. Durations, document names and notes stay out. Removing a choice invalidates its link immediately. Changes to the system index can take longer. Mode removal, replacing history and dashboard protection clear the selections.

## Local clients

See the [local API and extension guide](LOCAL-API.md) for per-mode grants, filters, history limits, output fields and examples. Each extension invokes the bundled helper over standard input with an expiring key. Select the smallest set of permissions in Settings → Integrations. Review access or revoke an extension from the same screen.

## Journal exports and launcher queries

In Personal → Journal → Day, choose Obsidian and select the notes to include. Totals and detailed time blocks are optional. Inspect the exact Markdown before choosing an [Obsidian vault](https://help.obsidian.md/Files+and+folders/Manage+vaults) or another folder. Each export creates a separate plain text file. Existing notes are untouched. Sealed capsules are excluded. A destination folder can have independent sync or plugin access.

To enable [Raycast Script Commands](https://github.com/raycast/script-commands), add [Integrations/Raycast](../Integrations/Raycast) as a script directory. Select today's overview, yesterday's overview, today's apps or timeline, yesterday's categories or focus controls. The selected menu mode opens in Chrona with its normal dashboard protection. The launcher receives no data and needs no key. Remove the script directory to disable these commands.

## Community templates

See the [community library](../Templates/README.md) for three dashboard and report pairs and contribution instructions. Choose a dashboard in Presets and undo it before leaving the panel. Reports → Templates supports individual card imports and exports. Imported templates preview the fields before applying them and keep local titles and masking preferences outside the file.

## Retention exceptions

Settings → Data supports previewing changes before explicit confirmation. The existing default carries forward. A specific app overrides its current category, which overrides the app interval policy, which inherits the default. Forever exempts a record type or group from age-based cleanup. Removing the exception restores inheritance. Changes affect future daily cleanup, including historical visits that now belong to a different category.

Set separate limits for web domains, activity context, purposes and access logs. Completed intervals can lose selected fields sooner and always lose them when deleted. Personal adds separate journal, habit, ratings and feedback, inventory event and weekly recap settings. Journal cleanup uses creation dates even for sealed capsules. Professional separates work entries. Plans, prices, financial documents and stored rules are retained. The preview counts deleted and clipped intervals and estimates hours removed at the displayed time. Backups and external exports retain their own copies.

## Local and encrypted database locations

Settings → Storage → Move this mode prepares a local folder or a native [encrypted disk image](https://support.apple.com/en-gb/guide/disk-utility/dskutl11888/mac). The AES-256 APFS sparse bundle grows up to 16 GB. Keep the password separately. Chrona does not save it. Choose a local volume outside cloud sync and keep both locations mounted through the next launch. The app takes a fresh SQLite snapshot before starting collection, checks integrity, foreign keys, counts and identity and switches this mode only. MCP and local API grants reset.

The complete active database is inside the new volume. Preferences, the local routing file, earlier databases and separate exports remain in their original locations. Older plaintext copies stay readable. Verify the new history and your recovery arrangements before retiring an older copy. While the image is mounted, normal macOS file permissions apply. Quit the app and its clients before ejecting. Unlock the image in Finder before relaunching.

If the volume is missing, mount it and retry from the mode picker. A prepared move can be cancelled. If the active copy cannot be opened, authenticate to return to the previous verified database. Later records remain in the other file. Never use an active SQLite database as a multi-Mac sync folder.

## Open export and Mac transfer

The [records guide](RECORDS.md) documents the JSON fields, verification and transfer procedure. Open Settings → Storage and choose Export records or transfer to another Mac. The JSON export is plain text. Only encrypted transfer documents are accepted for staging on a second Mac. A new store stays beside the active one until reopening. No network transport is built in.

## Permission center

Settings → Privacy → Permission center lists continuing integrations for this mode and individual API grants, with controls to revoke them. Review macOS Calendar, Reminders and Accessibility read permissions on the system tab. Changes to these system authorizations apply to both modes. Version tracking is managed in App inventory.

Filter the last 100 access entries by tool, integration or scope. The log includes the local API, MCP, voice and search, successful Calendar and Reminder reads, widget updates, inventory scans, scheduled backups, sync and authorized automation. Browser and editor activity is sampled at most once per integration per 15 minutes. Local file exports and general operating system activity are outside this log. Set an access retention limit in Data or clear the log directly.

## Professional task calendar

Planner → Calendar shows scheduled and recorded hours on a common scale within the month. Select a day and click an open task, or drag a task to a date. Review the time and optionally repeat up to 52 times. A collision rejects the whole series. Edit or drag one occurrence independently, or remove it and all later occurrences in that series. Task recurrence on completion remains separate from calendar repeats. Notes, tags and team carry over to the next task.

Each day shows its own share of overnight work. Log time opens a non-billable draft for the selected portion of a block. Review the times and confirm to create an entry. Timers appear after stopping. The calendar never adjusts foreground time. See [TrackingTime's manual entry workflow](https://support.trackingtime.co/en/articles/2437023-track-hours-manually) for the comparison.

## Reviewable work drafts

Professional → Timesheet → Drafts shows up to seven days at a time within the selected period. Chrona subtracts saved work across all projects and stops at the start of any active timer. Recorded projects take precedence, followed by a matching calendar block, the app's default and a project with at least three sessions and 80% of the app’s assignments to existing projects during the preceding 28 days. A removed project stays unassigned. Ignored and private apps never appear.

Review opens the normal entry editor. Bulk selection covers up to 200 displayed rows with a project. Confirmation checks for changes again and saves the whole selection as non-billable. Suggested titles use the task or project. App names remain visible only as evidence. The foreground timeline stays unchanged. See [Rize’s project attribution workflow](https://rize.io/).

## Capacity and staffing

Professional → Planner → Capacity covers all workspaces. Edit This Mac for your weekly schedule or add people and assign tasks in the planner. The initial schedule is eight hours on weekdays. Choose minutes per workday, working days and specific days off. The calendar checks conflicts per assignee. Only this Mac's blocks can supply suggestions for your own activity. Scheduled time can include other people while logged calendar hours come from this Mac.

Capacity compares weekly or monthly availability with saved hours plus future portions of open scheduled blocks. Billable utilization divides reported billable hours by capacity for the selected period. An overage is visible even with zero capacity. This Mac uses the Professional ledger. To include another person's totals, load an approved review JSON in their editor, check the range and save. Chrona keeps earlier days by default. Unsigned files do not verify identity. See [import options](#merge-approved-days-into-capacity). Only daily totals enter the forecast, with missing days excluded. No external hours enter your ledger or invoices. Task retention includes reported days and clear history removes those totals.

## Client dashboard and accounting

Professional → Timesheet → Invoices → Client statements groups by client, workspace and currency across all dates. Clear the project filter to see statements. Dashboard opens a local WebKit preview. Check project names and breakdown or dated payment history only if needed. Save HTML exports a standalone file with balances, a chart of up to twelve invoice months and expandable invoices. The file needs no server. It is readable by anyone with a copy and cannot be revoked. The app never sends it. The [Harvest client dashboard](https://support.getharvest.com/hc/en-us/articles/360048181172-Using-the-client-dashboard) also offers online payment workflows. Chrona can attach external links. Automatic settlement remains pending. A separate [temporary view](#share-a-temporary-client-view-through-your-https-proxy) can use a reverse proxy that you manage.

Accounting exports up to 100 selected invoices as CSV. Choose the date order and due interval in calendar days, initially 30. Each invoice has one line at full value, including already paid portions. Match customers and currencies, check for duplicates and handle payments separately. No import or payment is initiated by Chrona.

- [QuickBooks Online US](https://quickbooks.intuit.com/learn-support/en-us/help-article/import-export-data-files/import-multiple-invoices/L7E9Xrd8l_US_en_US) uses a five-field mapping for accounts without sales tax. Set the customer currency in QuickBooks.
- For [Xero](https://central.xero.com/0/article/Import-customer-invoices-US), download your customer invoice template. Chrona takes only the header, preserves column order and fills the invoice fields. Use the date order of your Xero region. Review drafts and complete account and tax details there.

## Browser task controls

See [browser setup](BROWSERS.md#professional-timer) to pair the Professional timer independently of domain collection. The popup sends a reviewed task and optional project to the running Mac app. A switch in Privacy revokes the timer grant.

## Personal activity summaries

Personal → Journal → Day → Review activities and tags creates one editable suggestion per activity block. A recorded purpose overrides the category for that interval. More than half of recorded time must match a category. Otherwise the suggestion stays mixed. Up to three existing app tags with at least 20% of the block's recorded time are suggested. These are estimates from visible app activity. App names remain visible as evidence in the review.

Check individual items and edit the labels. A preview contains only checked titles and recorded durations by default. Times, apps and tags each require a separate choice. Edit the final text before saving a plain text file or a Personal interval note. Notes keep the interval boundaries. Nothing is delivered automatically. See [DoneThat](https://donethat.ai/) for the workflow comparison.

## Daily coaching

Open Personal → Daily review → Coach. Set a short outcome for that day, mark it complete or clear it and save. The outcome follows personal ratings retention. It remains separate from time goals and journal exports. Choose questions or direct suggestions. During the current day you can start a short break or focus timer.

Reminders start off. Turn notifications on separately and choose one to four prompts a day. Each topic is eligible once per day, with an hour between prompts, during scheduled working hours between 07:00 and 21:00. Days off and active focus timers suppress coaching. The check uses the existing reminders path. Break prompts give way to other break reminders. A low self-reported energy score shortens the continuous activity threshold from 90 to 45 minutes. A refocus prompt requires an unfinished intention and five minutes in an app marked distracting. No personal text or app names appear in a notification. See [DoneThat’s coaching controls](https://donethat.ai/features/coach) for the comparison.

## Signed timesheets

Under Professional → Timesheet → Export, choose one workspace and Signed. Both parties need a local identity. Create or load one using the Mac Keychain. Compare the complete public keys through another channel. Use the same workspace name on both Macs. The requester authorizes the other person's key as Approver. The approver can authorize the requester as Contributor. People and roles are local to each Mac and workspace.

Preview the title, daily totals and billable time, choose the approver, then share the saved file privately. The file also carries the workspace, both public keys, a creation time and request ID. It is readable by anyone with a copy. Open it on the other Mac and save a signed decision. Open the reply on the originating Mac to compare the signed figures with the current selection. Chrona verifies signatures using [CryptoKit](https://developer.apple.com/documentation/cryptokit/curve25519/signing). Decisions cover only the displayed summary. Files can be reopened. There is no central ledger, enforcement of a single decision or automatic change to hours, staffing or invoices.

Chrona accepts requests and responses up to 30 days after creation. Only the most recent 500 request receipts are retained locally. Clear history removes receipts. Revoke a contact in Export or the Permission center to remove trust and matching receipts. Reauthorizing a contact cannot revive those receipts. The private key is separate from history and portable exports. Deleting it under Identity and contacts makes prior requests unusable on that Mac. Previously shared files remain with their recipients. Unsigned reviews still use the original file format without identity checks.

## Chromium toolbar

[Build the timer-only extension](BROWSERS.md#chrome-edge-and-brave-timer) for one browser at a time. A normal active HTTP or HTTPS tab, a paired timer key and an explicit start or stop are required. The Professional timer grant is independent of domain collection on Chrome, Edge and Brave.

## Scheduled client reports

In Professional → Timesheet → Export, choose a workspace, a named client and optionally a project. Clear team and tag filters. Expand Scheduled reports, select a cadence and choose a local folder. Review the previous completed period and the exact projects before authorizing. A folder synced by another app may copy your files elsewhere. Choose a private location.

The first report is due at the end of the period containing setup. Delivery runs on the original Mac during eligible tracking while Professional is enabled and any protected dashboard is unlocked. Chrona uses the original time zone, Monday weeks and calendar months. It checks the latest complete period after downtime and skips empty periods. An overlapping running timer defers delivery. The CSV contains one row per recorded day with date, total, billable and non-billable seconds. Task names, client names, project names, tags, rates and app history stay out. Project names identify projects locally. New projects are excluded. Removing or reassigning a selected project blocks delivery while the selection differs.

A schedule ID and period start identify each file. Conflicts and replaced folders block delivery. Inspect the schedule for the next date, last result and pending issues. Delivery errors retry during eligible use. Revoke in Export or the Permission center. Clearing or replacing history also removes schedules. Already written files and any copies remain. No email is sent.

## Professional timer shortcuts

In Professional → Settings → Integrations, connect an [Apple shortcut](https://support.apple.com/guide/shortcuts-mac/run-shortcuts-from-the-command-line-apd455c82f02/mac) by exact name. Authorize one per event, optionally limited to one project. A new authorization replaces the previous action for that event. Start runs for a manual timer started inside Chrona. Stop runs only after a successful manual save of such a timer. Automatic stops, checkpoints, browser commands, time edits and offline reports are excluded.

By default the shortcut receives no input. Optional JSON on standard input includes version, event, seconds and billable status. A separate option adds the task title and project. Review the sample and the shortcut's own permissions. It may contact other services. A second event of the same type is skipped while the first invocation is running. Failures leave the time entry intact. Revoking in Integrations or the Permission center stops future invocations. A shortcut already running may still finish. Permissions are local and reset on history replacement or clear.

## Optional meeting follow-up

In Personal → Daily review → Coach, allow at least one reminder a day, then choose a calendar and confirm the selection. The system permission allows full event access. This feature uses a [time-limited calendar query](https://developer.apple.com/documentation/eventkit/ekeventstore/predicateforevents%28withstart%3Aend%3Acalendars%3A%29) for the selected calendar. Chrona stores its local identifier. Titles, attendees and event times are excluded from history and the access log.

With notifications on, eligible coaching checks at most every five minutes. Current events and events starting within five minutes suppress coaching. During the fifteen minutes after a busy event lasting at least five minutes, Chrona can ask about next steps once per day. All-day, cancelled and free events are excluded. This uses the existing reminder allowance, cooldown, workday, activity and focus checks. A protected dashboard must be unlocked for calendar queries. Disconnect in Coach or the Permission center. The operating system permission is separate.

## Inspecting charts and controls

Open Daily values, Hourly values or Session counts below the corresponding chart for its numbers. Overview summaries combine the metric name, value and sample context. App transitions also expose destinations and counts in the accessibility tree.

For a local developer check, run `swift build --product Chrona` followed by `swift scripts/check-accessibility.swift --all` in an environment with Accessibility permission. The script uses synthetic preview processes, isolated preferences and read-only queries to the windows it launches. The default checks ten pages. The expanded suite checks the order of date fields and key review steps for Linear, ClickUp and QuickBooks, including the sandbox confirmation before creation. Pass individual page names such as `overview work.tasks` or use `--verbose` to inspect roles. Separately test keyboard navigation, VoiceOver, focus indicators and modal editors. Use `CHRONA_PACKAGE_DIR` to put test archives in a separate directory.

## Category break totals

Personal category reminders count eligible apps below the menu's first five, including live time. Ignored apps and private bundles stay out of these totals. Changing the menu label refreshes the display. Chrona skips hourly grouping when the menu label does not need a chart.

## Payment links

Under Client dashboard → Payment links, paste a direct [Stripe payment link](https://docs.stripe.com/payment-links/share) on buy.stripe.com or a [Square checkout link](https://developer.squareup.com/reference/square/checkout-api/retrieve-payment-link) on square.link/u/ for each open balance. Custom hosts, user-supplied parameters and Stripe test links are unsupported. Confirm the recipient, currency and current balance with the provider, then attach. Each URL can serve one invoice in this export. Return to the preview to save.

The preview has inert labels. Only the saved HTML contains working links. Closing the dashboard discards the drafts. If any invoice changes, reopen and review the statement. The link format does not verify who owns it, the amount or payment status. After payment, disable that link with the provider and record the payment in Chrona. Removing it from a new copy cannot recall an earlier file.

## Starting from an issue

The [Toggl extension](https://support.toggl.com/en-us/article/toggl-track-browser-extension-132qk56/) connects tasks to timers. In the [Chrona popup](BROWSERS.md#professional-timer), click Suggest task from this tab to suggest a service name and optional task code. Review the editable label and press Start. No new browser permissions are required.

## Dashboard keyboard guide

Press ⌘/ to show the guide. ⌘K opens page search, including during presentations. Type a page name, move with the arrows and press Return. Escape closes the sheet. On dated pages, ⌘0 jumps to today, ⌘1 through ⌘4 choose a day, week, month or year where available, and ⌥⌘← or ⌥⌘→ move through periods. ⇧⌘D opens the date picker. Date shortcuts follow the controls available on each page.

## Idle and power behavior

Chrona schedules a check shortly before an idle threshold if the next check would land at that threshold. This helps separate ongoing typing from inactivity. Economy mode still uses longer intervals for idle, context and optional audio checks. Changes in thermal state trigger a fresh scheduling decision.

## Planner fields and search

Professional → Planner → Edit → Fields offers text, numbers, dates, checkboxes and single-choice lists based on [task custom fields](https://support.trackingtime.co/en/articles/5307414-custom-fields). Add up to 16 distinct names and separate up to 25 choices with commas. Numbers accept six decimal places without thousands separators. Recurring plans carry the field values forward. Full Professional history exports include these fields. They do not become part of time entries, invoices, MCP results or partial exports.

Search open or completed tasks by client, project, title, notes, tags, team, subtask or field. Sort the results by priority, due date, project or client.

## Link files to a task

Choose Planner → Edit → Files → Link files. Save to keep up to 12 links to regular files on local disks. Show in Finder resolves the bookmark on demand and checks the file identity. A moved file may still resolve. If it cannot, reconnect the volume or relink it. A replacement file can require relinking too.

The local Professional database stores the original name and Mac bookmark. The contents stay in the original file. Cancel discards edits. Removing a task or link preserves its documents. The links are omitted from recurring copies, reports and portable exports. Restoring a full history replaces local links. A complete database move carries the local settings with it.

## Planner week views

In Professional → Planner → Calendar, switch from month to week for scheduled and logged time on a common scale. Choose Team for scheduled time per person. Compare each day's load with their weekday and day-off settings. An exclamation mark flags overload. With a workspace filter this covers only the selected work. Logged hours at the top always come from this Mac.

Stacked colors show the five leading projects across both measures and combine the rest. Select any date to see its blocks and individual entries. Each week uses the first weekday set by the calendar. Overnight entries split at local midnight, including weeks spanning two months or years.

## Profitability estimates

In Professional → Timesheet → Financials, use Hourly rates. This Mac uses each project's current revenue rate by default. Each other person has an optional billable rate for imported approved days. Set hourly labor costs to include non-billable hours as well. Costs are optional, apply retrospectively, and are included in full Professional backups. Rates do not change issued invoices. Use one currency. Blank rates leave estimates incomplete. Zero revenue leaves percentage margin undefined.

As in the [Harvest profitability report](https://support.getharvest.com/hc/en-us/articles/25342727197581-Profitability-report), compare revenue, labor, expenses and profit. Client and project results apply local project expenses directly. Matching task titles, team names or first tags group together with expenses on a separate line. Rounding by group can cause small differences. Person includes approved daily totals only without client, workspace or project filters. Imported totals have no local project assignments. Expenses stay with this Mac.

## Budget alerts

Set a billing budget and hourly rate in Professional → Projects. The Planner shows an alert if projected usage reaches 90%, could reach the limit or has already reached it. Open Timesheet → Financials for the projection and the first scheduled block that could reach the limit. The outlook combines all saved local billable hours with the next 30 days of scheduled, incomplete work assigned to this Mac. It assumes all these future blocks are billable at current rates. In-progress timers, unscheduled estimates, other people's hours and expenses stay out. The period-specific comparison remains separate.

## Reminder scheduling and Intel verification

Granting notifications alone causes no reminder queries. A minute check covers enabled goals and active reminders. Only reminders that depend on current usage request a fresh menu summary. Weekly summaries and software costs share a separate hourly check. There is no additional polling timer.

Maintainers can run Test and release manually on main to test the universal app’s Intel slice in a synthetic session on a [GitHub-hosted Intel Mac](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) with [Xcode 26.3](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md). Manual runs cannot publish a release. Pushes and release tags retain the Apple Silicon job.

## Suggesting a document or ticket

The [service integrations supported by Toggl](https://support.toggl.com/en-us/article/toggl-track-browser-extension-132qk56/) include work documents and customer support. In Chrona, use Suggest task from this tab to insert a ticket reference or a generic document service. Add a short description before starting. The [supported formats](BROWSERS.md#professional-timer) avoid copying document IDs, private workspace names or ticket subjects.

## Repeated work review

In Professional → Timesheet → Hours, expand What could I automate? to run a local [automation audit](https://rize.io/blog/find-automation-opportunities-time-audit). It ranks completed local entries by time in the current selection. A candidate needs the same normalized task title, project and team on at least three distinct local start dates after clipping. Blank and default untitled tasks are ignored.

Review the dates, choose a hypothetical percentage of time saved and set a one-time setup cost in minutes per task. Negative results show extra time. Suggestions point to recurring tasks, calendar review, scheduled reports or timer shortcuts. The analysis does not activate them, change records or predict future usage.

## Fixed-fee projects

In Timesheet → Financials → Fixed fee, choose a project, price and inclusive dates. As in [Harvest’s fixed fee breakdown](https://support.getharvest.com/hc/en-us/articles/25342727197581-Profitability-report), a higher invoiced total takes precedence. Chrona matches project, client, workspace and currency. A different system currency leaves the estimate incomplete until reviewed. Revenue follows the local Gregorian dates covered by the selected period, with rounding that preserves the full amount across adjacent whole days. Removing the assumption restores hourly estimates. Billing, payments, budgets and the hourly summary remain unchanged.

Split revenue by logged time or evenly among task, team or first tag groups. Projects with no hours keep their revenue, shown as unallocated when there is no matching group. Remote approved days lack project details and still use person rates. Full Professional backups include these assumptions.

## Taking selected task files to another Mac

In Professional → Planning → Edit → Files, choose Copy, select individual documents and choose a folder. Chrona creates a new folder with independent copies including content and extended attributes. This action is separate from saving the task. A synced destination may share the files. Removing a link or deleting a task leaves exported copies intact.

The destination must be on a local volume. Files with matching names receive numeric prefixes. Reconnect missing volumes or relink renamed documents before copying. Stop cancels between files and discards the unfinished batch. On another Mac, choose Link files to associate the copies with a task.

## Browser page menu

Build the [optional Chromium menu](BROWSERS.md#optional-chromium-page-menu) to review a Professional task from a page’s context menu. It prepares a draft on a normal HTTPS tab and requires an explicit Start. The default bundle retains toolbar-only controls.

## Review Stripe Checkout files

For a Stripe link only, optionally send the displayed invoice code on click. The saved link then includes a [Stripe client reference](https://docs.stripe.com/payment-links/url-parameters). It is a matching hint that can be edited by anyone with the URL. It does not authenticate an invoice.

In Professional → Timesheet → Invoices → Match Stripe JSON, choose a single JSON event up to 1 MiB. Chrona checks for a live, paid, one-time [Checkout session](https://docs.stripe.com/api/checkout/sessions/object) in a completed or async payment succeeded event. It checks the invoice code across the ledger, current filters, date, amount and currency. Supported [two-decimal currencies](https://docs.stripe.com/currencies) are BRL, USD, EUR, GBP, CAD, AUD, CHF, NZD, MXN and INR.

A local file is unverified. Check the account, recipient, currency, amount, refunds and manual entries in Stripe and Chrona before confirming. Confirmation records the event time, amount and a fingerprint of the PaymentIntent ID. Duplicate protection lasts while the payment remains recorded. The full file, customer details and original payment ID are discarded. This feature does not process payments or monitor refunds. A separate CLI lookup can retrieve one event from Stripe.

## Intel graphics

Custom charts use a flipped AppKit drawing view on Intel and SwiftUI Canvas on Apple Silicon. Shared geometry keeps gradients, clipping, interaction and text consistent. To inspect the Intel rendering path on an Apple Silicon development Mac, use a debug preview with `CHRONA_QUARTZ=1`. The packaged Intel verification still exercises both dashboards and all three menu configurations.

## Activity calendar navigation

Tab into the year and use Up or Down for days and Left or Right for weeks. Return opens the selected timeline. Pointer users can inspect a date under the grid or click it to open. Each hourly row exposes a single spoken summary.

After a debug build, run `python3 scripts/check-navigation.py --all` to walk the native key-view loops in both languages including selected dialogs. This checks reachability around the loop and reverse order, using AppKit field-editor commands for text fields. It cannot confirm every control is present, that focus is visible or that VoiceOver reads the intended order.

## Review an issue in place

The [inline Chromium variant](BROWSERS.md#optional-inline-review-button) can pin a control on one supported tab after a toolbar click. It opens Chrona’s extension popup to review and optionally start a timer. Reload or close the control to remove it.

## Temporary client view on this Mac

In Professional → Timesheet → Invoices, open the client dashboard, choose project and payment details, then Temporary view. Start a read-only snapshot for 5, 15, 30 or 60 minutes and open it in your browser on this Mac. Anyone who has the address on this Mac during that period can view the statement. Checkout links stay out. Chrona sends no invitations and does not publish the page to the internet. Closing the sheet, locking or revoking ends new access. Previously loaded tabs, browser history and saved copies may remain.

## Professional app timers

In Settings → Integrations → Timers by app, choose a known app, project if needed and task name. Enable the rule to record non-billable work during active foreground use, including browsers. The rule does not read page content. It follows the same idle and optional media rules as app tracking. Switching away, pausing, locking or reaching an excluded period closes the entry. Returning to the app starts a new one. Manual stops hold until an app change. Existing timers take priority. Automatic starts and stops never run timer shortcuts.

Rules stay on this Mac. Remove them here or in Settings → Privacy. Ignored and anonymous apps are ineligible, and rules tied to a missing project pause. History replacement or device transfer clears these grants.

## Import into planning

In Professional → Planning → Open → Import, select a source and choose a JSON file. Use one page of [GitHub issues](https://docs.github.com/en/rest/issues/issues#list-repository-issues), [Asana project tasks](https://developers.asana.com/reference/gettasksforproject), [Notion data source query results](https://developers.notion.com/reference/query-a-data-source), one [Todoist API](https://developer.todoist.com/api/v1/) tasks or projects page, or choose Other apps for this schema.

```json
{"results":[{"id":"example-1","title":"Review","day":"2027-01-25","minutes":30}]}
```

Use a stable ID per source. Prefix custom IDs with the system and workspace. Limit each file to 2 MiB and 500 rows. A single Notion date property supplies the day. Todoist tasks use their due day and duration in minutes if available. Calendar dates keep their source day. Timed Asana deadlines use the Mac time zone. Set the fallback day, minutes and destination project before choosing rows. Review each extra result page separately. Imported tasks keep a digest of the source and ID to prevent duplicates while the plan exists. Completed local plans count too. New Todoist projects start with no client and a zero rate. Names already present are skipped. No time or billing entries are created.

## Connect once for task review

In Professional → Planning → Open → Import, select GitHub Issues, ClickUp, Linear, Asana, Notion, Todoist tasks or Todoist projects. Choose Connect and check the destination domain. For [Notion](https://developers.notion.com/reference/query-a-data-source), use a read-only connection and a data source ID with access granted. For [Todoist](https://developer.todoist.com/api/v1/), use a token for the selected account. Keep credentials out of files, screenshots, issues and logs.

Fetch for review sends any supplied token to the provider over HTTPS. Requests use the selected repository, project or data source ID when applicable, pagination parameters and a page cursor when needed. No Chrona history is sent. The default is five pages of 50 results, up to 2 MiB per page. ClickUp uses five pages of up to 100. Other services can request ten pages for one manual review. Additional pages can be imported as JSON. Cancel stops pending work. Completed requests cannot be recalled. The default read keeps no stored token. Saving an encrypted connection is optional. Chrona follows no redirects and logs the provider, request time and type of read locally. Disable the credential at the provider to revoke it. Saving reviewed items is a separate step.

## Schedule a Calendar timer once

In Professional → Tasks, read a day in Compare with Calendar. Choose Schedule timer for a future event and check the project and time. Chrona queues up to 20 non-overlapping occurrences of at most one day each in memory. Cancel in Tasks. Quitting, disabling Professional or replacing history clears the queue.

Chrona rechecks the selected calendar at the scheduled time. It skips canceled, declined, missing, moved or renamed events, missing projects and unavailable access. The title check uses the first 200 characters. It also skips if another timer is running, the Mac is inactive or tracking is unavailable. A start must happen within 30 seconds. Only time from the actual start counts. A switch to excluded or anonymous activity, idle, pause or lock can stop the timer early. No automatic restart. The original end caps the entry even when a sample arrives late. Changes after start are not monitored. No Calendar writes or timer shortcuts.

## Personal experiments

In Personal lab → Experiments, only days with recorded activity whose cutoff has passed contribute to the score. Sessions spanning local midnight contribute the time inside each window. The comparison uses the elapsed portion of the trial and the corresponding part of the previous period. To reproduce the optional scoring benchmark on synthetic data, run `CHRONA_BENCHMARK=1 swift test -c release --filter ExperimentTests`.

## Git activity by date

Under Mac & code → Developer insights, select a repository root and assign an alias. Editor activity in the selected workspace depends on the optional Accessibility integration. Compare commits reads local HEAD timestamps on demand between the first and last editor activity in the selected data. The daily chart merges overlapping activity and counts up to 5,000 commits inside those intervals, in the next 15 minutes or at other times within the comparison. The panel reports truncation and includes all authors. It is unsuitable for attributing work to anyone. Chrona keeps the comparison in memory. The access record contains the type of read without the repository path, timestamps of commits or source code.

## Personal smart reminders

In Personal → Rules → Reminders, create up to 20 local reminders. Choose weekdays, earliest local time, any eligible app or a specific app or category, and optionally a minimum time in the current activity interval. Each interval starts over after a session split. Only time since local midnight qualifies. Enable notifications in General. Chrona uses existing foreground samples. It waits during focus, quiet meetings, excluded activity and paused or private time. Delivery also depends on macOS notification settings.

Rules run once per local day. Skip today or snooze for one hour to allow another check. Smart alerts are spaced at least a minute apart. Preview sends nothing. Only opt in to showing custom text if it can appear in Notification Center. Protected history always hides the message. Deleting usage preserves these settings. Replacing history from a portable archive clears them and Mac transfer includes the rules with notifications and message previews disabled. Full open JSON exports include reminder text. No access to Apple Reminders is required.

## Automatic planning intake

In Professional → Planner → Import, select a source, choose automatic import, select one local JSON file and review the destination. Any app able to replace this filename in the original directory can add records. Trust only a dedicated file you control. For example, a Shortcut can atomically replace a file in the Other apps format. Start with `{"results":[]}` and add rows with stable unique IDs. Use a complete page of at most 500 rows and 2 MiB.

The first read remembers current eligible IDs without importing their contents. Chrona checks for changes every five minutes during active, eligible work on this Mac. A protected dashboard must be unlocked. Use Check now to request an immediate read during allowed hours. Automatic import accepts up to 50 new IDs per read and 5,000 total, including the baseline. Replayed IDs, including edits and items deleted locally after import, stay skipped for the life of this authorization. The file is read-only. Missing dates default to the day of import. New projects start with zero rates and no client. This workflow adds no time or charges.

Revoke in Import or the permissions center. Imported items stay in the planner. The filename, grant and baseline are excluded from portable history. After revocation or a directory replacement, choose the file again to start with a new baseline.

## Read Atlas charts as lists

Choose Values next to the chart selector. Search by date, category, app, time or duration, according to the current chart. Navigate the native list with the arrow keys. The list shows the same active-day or month buckets as Time river, all directed links between the ten leading apps for Transition flow and the center and its switch counts for the network views. App race stops at the selected moment. Day replay lists the day and marks the current session. No extra recording or export is involved.

## Compare accounting balances

Professional → Timesheet → Invoices → Client statements → Accounting. Select a provider and 1–20 invoices previously exported by Chrona. Compare balances shows the exact invoice numbers. Choose the provider’s JSON query response for just these numbers, up to 2 MiB, or explicitly authorize a single HTTPS read. A file is unverified. Neither path changes invoices or payments. Check credits, refunds and payments separately. This is a point-in-time comparison.

- For [Xero invoices](https://developer.xero.com/documentation/api/accounting/invoices/), use your tenant ID and a temporary OAuth access token with [invoice read access](https://developer.xero.com/documentation/guides/oauth2/scopes/). Only authorized or paid customer invoices are comparable.
- For [QuickBooks Online invoices](https://developer.intuit.com/app/developer/qbo/docs/api/accounting/all-entities/invoice), use your company ID and a temporary OAuth access token. Chrona uses a [production query](https://static.developer.intuit.com/output_html/qbo/docs/learn/explore-the-quickbooks-online-api/data-queries.html) on document numbers. A missing currency or customer name requires manual review.

Use an access token from your own authorized integration. Keep client secrets and refresh tokens out of Chrona. The request sends the displayed codes, account ID and access token to the selected service. It excludes local names, balances and work details. The local access log records a request attempt with the provider, scope and time. The connection uses no stored token or redirects. Cancel stops pending work. A sent request cannot be recalled. Revoke access through the provider.

## Share a temporary client view through your HTTPS proxy

Professional → Timesheet → Invoices → Dashboard → Temporary view defaults to This Mac. My HTTPS proxy is for operators of a dedicated HTTPS domain and a reverse proxy on this Mac. Chrona has no hosting service. Verify the proxy with synthetic data first. Use a dedicated hostname with a valid certificate, disable caching and URL logging on all intermediaries and restrict access to the intended client. Keep other services off that local port. The URL grants access to its holder while active.

1. Configure an HTTPS-only virtual host on port 443. Forward the exact path over HTTP/1.1 to 127.0.0.1 on your chosen port between 49152 and 65535. Forward only the statement route, a slash followed by two consecutive uppercase UUIDs including hyphens. Preserve the exact domain in Host without a port. Set X-Forwarded-Proto to https at the trusted proxy. Chrona cannot verify the certificate, ownership or client authentication on that proxy.
2. For Apache see [reverse proxy configuration](https://httpd.apache.org/docs/2.4/mod/mod_proxy.html) and [request headers](https://httpd.apache.org/docs/2.4/mod/mod_headers.html). An isolated example of the forwarding step is in [the local test](../scripts/test-portal-proxy.py). Its temporary certificate and test configuration are for loopback verification only.
3. Review the statement including optional projects and payment history. Enter the domain and local port, confirm authorization and select the expiry. Start sharing, check the address and share it privately. The proxy can read the statement. Chrona sends no invitations, excludes checkout links and retains no link across sessions. The audit log records the requested fields and time.
4. Keep this Mac and window active. Revoke now, close the window or lock Chrona to stop new reads. Remove the proxy route after use. Anyone who opened or saved the page can keep a copy. Clipboard managers and browser histories may retain the address.

## Merge approved days into Capacity

In Professional → Planner → Capacity, edit or add a person, fill in their name and choose Import totals. On the approving Mac, choose Signed approval for a response signed with its current review identity within 30 days of the original request. The sender must still be an authorized contributor in the named workspace and use the exact name of this person. Check the name and workspace in the preview. Unsigned approval is a separate option for the original file format. Verify those files independently.

New days only preserves saved dates. Update overlaps also replaces changed dates from the incoming file. Replace all removes saved dates missing from the file, listed before the incoming rows. A confirmation is required for changes to existing days. Import and save commits the availability form and totals together. The forecast combines all workspaces, so use full daily figures for that person. A later report for the same day never adds two sets of hours. Only totals are kept. No personal activity, work entries, invoices or payments are imported.

## Navigate an Atlas year

In Activity calendar or Year in pixels the full year takes one Tab stop. Up and Down move a day, Left and Right move a week and Return selects the date. The grid announces the date, time and top category, where available. Hover to compare another date or click to keep the selection. The main Calendar page uses the same keys and opens the timeline on Return.

## Asana project tasks

In Connect, enter the numeric Asana project ID and a token authorized to read its tasks (`tasks:read`). Review the open tasks and choose the destination project in Chrona. Asana tasks must include an explicit incomplete status. Fetching requests only task identity, name, status and due fields. A deadline with a time appears on the local day of that instant. A date without a time stays on the original calendar day. For a local import or automatic folder intake, include the same fields in a [project tasks response](https://developers.asana.com/reference/gettasksforproject). Use a complete page for automatic intake.

## Budget refresh

Professional releases the database queue before computing upcoming budget crossings. Changing the visible projects or active timer cancels the previous read. Leaving the view cancels its work.

## Review a project from Shortcuts

Enable Review project names from Shortcuts under Professional → Settings → Privacy → Siri & Spotlight. Add the action Review a Professional project in Chrona to a Mac shortcut. Pass one name of up to 120 characters from a previous step, including an assistant. True means Chrona accepted the draft for review. Edit the details, then choose Save or Cancel. The action never selects a project or starts a timer. No client or hourly rate is supplied by the shortcut.

This requires local device authentication and an available Professional dashboard. Pauses, off hours, private hours, an existing sheet and dashboard protection block the action. The permission center can revoke it. The access log identifies the request and its scope without the proposed name. Locking the dashboard discards a pending draft.

## Review GitHub issues

Choose GitHub Issues in Professional → Planning → Open → Import. Connect takes `owner/repository`. Leave the token empty for public repositories. For private repositories, select a fine-grained token limited to the repository with read access to Issues. The [repository issues endpoint](https://docs.github.com/en/rest/issues/issues#list-repository-issues) also returns pull requests, which Chrona skips. The read stops after a short page or the selected limit of five or ten pages of 50. No repository changes are made.

Local JSON and automatic intake take an array from that same endpoint. Only open issues become candidates. The proposed task title includes the issue number. A digest of the issue ID prevents duplicate imports even if the title changes. Choose a distinct destination project per repository to keep issue numbers clear.

## Look up one Stripe event

In Professional → Timesheet → Invoices choose Find via Stripe CLI. This requires the [official Stripe CLI](https://docs.stripe.com/cli) already installed and authenticated outside Chrona. Check its displayed path and default account. Chrona checks for `stripe` in `/opt/homebrew/bin` and `/usr/local/bin`. Never paste an API key into the event field.

Enter the Checkout event ID beginning with `evt_`. Read live event invokes [event retrieval](https://docs.stripe.com/api/events/retrieve) in [live mode](https://docs.stripe.com/cli/resources). Stripe limits event retrieval to the last 30 days. The command receives the event ID, with no invoice or activity details. Chrona records the read request locally without the ID. Cancel stops waiting and requests CLI termination. It cannot recall an already sent request. The CLI may have its own logging or update behavior.

Verify the account, recipient, invoice, currency, amount, any refunds and existing payments before recording a payment. This step changes only the local ledger. The same balance and duplicate checks apply to both input methods. The lookup cannot detect subsequent changes or replace checking the Stripe dashboard.

## Firefox page review

The optional [Firefox timer-only build](BROWSERS.md#firefox-consent-and-timer-only-build) can add a page menu to the task review popup. It leaves domain collection out. Pair the timer to allow website activity and select Suggest task once to authorize references. Re-pair any existing domain bridge in the combined Firefox extension after updating. The Professional timer still requires a manual Start.

## Compare the plan by time

In Personal → My routine → Ideal day choose By time. The list places planned blocks and the intervals between them in order. Use the arrow keys to move through the rows. Planned shows scheduled blocks. Unplanned shows recorded time outside them. Other categories highlights blocks with activity in a different category. Each row lists the category totals, time matching the plan and elapsed time without a visible record. Upcoming time appears separately. The view excludes ignored and private apps and respects rest days and local clock changes.

## Explore time by tag

Try “Top tags last week”, “Time with tag Studio last week” or “Compare tag Focus today vs yesterday”. Follow up with “And yesterday?” to retain the selection. Each tag’s share uses all visible time in the period. Apps can have multiple tags, so shares may add up to more than 100%. Select an app, category or tag in a ranking to inspect its time and source sessions for the same dates. Private and ignored apps stay hidden.

## Ask about a project

Try “Top projects last week”, “Time in project Atlas this month”, “Time without a project today” or “Compare project Atlas today vs yesterday”. Use a unique project name from the current mode. Open a project from the ranking to inspect its top apps, including for older project names. Select an app to see its visits for that project. A date follow-up keeps both selections.

Chrona counts visible foreground time using the project recorded in each session. Changing an app’s default project leaves past assignments intact. Task timers, manual work entries and invoices stay separate.

## Firefox task button

Build the [Firefox inline variant](BROWSERS.md#optional-firefox-inline-review) to pin a removable review control on a supported task. Pair for each Firefox session. Only the extension popup can submit a timer command.

## Review Linear projects and issues

In Professional → Planning → Open → Import, choose Linear projects or Linear issues. Use Connect with a personal key restricted to reading the intended teams. Chrona sends a fixed [GraphQL query](https://linear.app/developers/graphql) for visible open projects or your [assigned open issues](https://linear.app/developers/filtering). It follows up to five or ten [pages](https://linear.app/developers/pagination) of 50. A partial response with errors cancels the read. Keys are saved only with the encrypted connection option.

Review project names or issue codes, titles and due dates before import. Choose JSON also accepts a single response with `data.projects` or `data.viewer.assignedIssues`, including nodes and pageInfo. Local automatic intake only reads the selected file. Comments and descriptions stay out of the plan. There is no write to Linear or automatic network sync.

## Route imported tasks to projects

Set a default project when importing several tasks. Each row lets you keep that default, choose a different project or explicitly leave the task unassigned. For Linear issues or Other apps JSON with an optional `projectName` string, enable Match unique project names to use an existing local project when exactly one name matches, ignoring case. A manual choice always wins. Check the rows before saving. Missing and ambiguous names fall back to the default. No projects are created by a task import. The automatic local feed keeps its original destination.

## Import a ClickUp list

In Professional → Planning → Open → Import, choose ClickUp. Choose JSON accepts a [Get Tasks](https://developer.clickup.com/reference/gettasks) response. Connect takes a numeric list ID and a [personal token](https://developer.clickup.com/docs/authentication). The request is limited to five pages of 100. It excludes subtasks, archived items and completed work. Chrona keeps names, due days and estimates rounded up to whole minutes. The list name can suggest a local project. Review [dates](https://developer.clickup.com/docs/general-time) in the Mac’s time zone, especially when list members use different zones. Tracked hours and descriptions are ignored. No account changes are made.

## Explore answer charts

Expand Usage over time under an answer. Compare both periods separately. A day uses hourly bars, longer periods use days, months or years. Repeated local hours remain separate. The chart cuts off at the current time and leaves gaps for intervals without matching records. Colors show categories. Expand All categories for totals. Choose the peak, select a bar or drag across a range to ask about that period with the same filters. Use ← and → to inspect bars and Return to open a selection.

## Keyboard ranges

Focus a usage chart, inspect a bar with ← or → and hold Shift while moving to extend the selection in either direction. The highlight shows the combined duration. Return opens that interval when the chart supports navigation. Esc clears the selection. Open the keyboard guide with ⌘/.

## Create a Xero draft

In Professional → Timesheet → Invoices → Client statements → Accounting, choose Xero, set the payment terms and select one invoice with no payments. Choose Prepare Xero draft. Use the tenant ID, existing [contact ID](https://developer.xero.com/documentation/api/accounting/contacts/) and a temporary OAuth token with contact read and invoice management [scopes](https://developer.xero.com/documentation/guides/oauth2/scopes/). Review is local. Keep the CSV option for offline use.

Only Create draft in Xero makes requests. Chrona checks that the contact is active, the name matches and the invoice number is unused. It rechecks the local invoice and submits one [draft sales invoice](https://developer.xero.com/documentation/api/accounting/invoices/) by PUT with an [idempotency key](https://developer.xero.com/documentation/best-practices/data-integrity/idempotency). One [inclusive](https://developer.xero.com/documentation/best-practices/data-integrity/taxes) line carries the full amount, quantity one and the Chrona invoice number. Check the destination, dates, currency, account and taxes in Xero. No customer email, approval or payment is requested.

Stop waiting cannot recall a request. Check the number in Xero before retrying any uncertain result. The local access log records attempts without IDs or amounts. The token is discarded. Revoke the connection at the provider. This workflow has been exercised with simulated responses only.

## Timesheet refresh

Changing dates, team, tags or project cancels the previous request. Hours, expenses and invoice status come from the same local read. Only saved, stopped entries contribute to totals.

## Inspect logged hours

Open Professional → Timesheet → Hours and select a day or project to see the individual entries. Switch between all time, billable time and non-billable time. Each row shows manual or timed origin, local timestamps, team and tags. Only the portion inside the selected period and day counts. Opening the list leaves the original entries and invoices intact.

## Record a saved task in ClickUp

In Professional → Tasks, select the share button beside a saved entry and choose Review for ClickUp. Review the full local timestamps even when the list shows a shorter period. Enter the numeric ClickUp Workspace ID, the original task ID and a personal token. A linked imported plan must match the original ClickUp task. Check in ClickUp sends the IDs, token and date range to api.clickup.com. Chrona checks the [task](https://developer.clickup.com/reference/gettask) and [your entries](https://developer.clickup.com/reference/gettimeentrieswithinadaterange) within a day either side of the period. Returned overlaps or active timers block creation.

Confirm the destination before choosing Create time entry. Chrona repeats the checks and submits the [task ID, start, duration and billing flag](https://developer.clickup.com/reference/createatimeentry) once for the authenticated account. Local labels, title and notes stay private. The token is discarded. Revoke it in ClickUp. The local audit records attempts without task IDs. A provider change between checks and submission is possible. Stop waiting cannot undo a request. Verify any uncertain result in ClickUp before retrying. Tested using simulated responses.

## Update tasks you imported

Reopen Professional → Planner → Import with a fresh JSON page or a one-time connection. New and Changes appear when an open task matches a unique imported identifier and a supported field changed. Choose individual titles, due dates and estimates. No field is preselected. Both tabs are saved together. Missing values never erase local ones. The import leaves the destination, scheduled blocks, steps, notes, files, logged time and completed tasks alone. Review changes again if the book changed. Automatic file intake still adds new tasks only.

## Ask about hours

Try “Top apps yesterday evening”, “Time in Safari over the past hour”, “Tempo total nas últimas 24 horas” or “Compare this morning vs yesterday morning”. Early hours run from midnight to 06:00, morning to noon, afternoon to 18:00 and evening to midnight in local time. A comparison in progress stops at the corresponding time yesterday. Rolling periods use elapsed minutes or hours across daylight saving changes. Choose 15, 30 or 60 minutes or 1, 2, 3, 4, 6, 12, 24 or 48 hours. Use “last hour” for one hour. Hourly charts retain partial bars and show the day on midnight ticks.

## Create an issue from planning

In Professional → Planner, select Create issue → Linear on an open, unlinked task. Enter a personal API key restricted to the relevant teams with read and issue creation permissions. Load teams reads up to 500 names and IDs from [Linear](https://linear.app/developers/graphql). Select a team, edit the outgoing title and review the destination. No team is selected by default.

Create in Linear rechecks the team and local task and submits the title and team ID once. The team can see the issue. Chrona links a confirmed issue using its import identifier without renaming the local task. The provider controls initial status. If linking fails, use the displayed issue code to locate it. Check Linear before retrying an uncertain result. Disconnect or close to forget the key. Revoke it in Linear. Tested with simulated responses.

## Temporary planning checks

In Professional → Planner → Import → Connect, leave both recurring options off for one read or explicitly choose checks every 15 minutes for up to two hours. One provider can be monitored at a time. The key and latest results stay in memory. Only active, eligible use triggers a check. Changes appear on the Planner import button. Review results from Import and select which items and fields to save. New results never update tasks automatically.

Disconnect from Import or revoke in the permissions center. Closing the dashboard, pausing, locking, replacing data, disabling Professional, a failed read or expiration ends the session. Unsubmitted results from that session are cleared. Previously imported tasks stay. Disable the key at the provider to revoke access outside Chrona.

## Create a QuickBooks invoice

In Professional → Timesheet → Invoices, open Accounting from a client statement and choose QuickBooks. Select one unpaid USD invoice with no payments. Start with a [sandbox company](https://static.developer.intuit.com/output_html/qbo/docs/develop/sandboxes/manage-your-sandboxes.html). Switching to a live company clears all fields. Enter company, customer and service item IDs and a temporary OAuth access token. Checking sends the token, IDs and invoice number to Intuit. Chrona checks for a US company with USD home currency, custom numbering and [sales tax](https://static.developer.intuit.com/output_html/qbo/docs/workflows/calculate-sales-tax/automated-sales-tax-for-us-locales.html) off. The active customer's display name must match exactly. Use a non-taxable service.

Review the host, company, client, service, amount and dates. Check the company's own automations before continuing. Check the box and confirm to create one [invoice](https://developer.intuit.com/app/developer/qbo/docs/api/accounting/all-entities/invoice) with an outstanding balance. Chrona repeats the checks, including the invoice number lookup, before posting one line for the total with IDs, dates, currency, number and a stable [request ID](https://static.developer.intuit.com/output_html/qbo/docs/learn/learn-basic-field-definitions.html). Task details stay local. Chrona does not request delivery or payment, store the token, change the local invoice or retry automatically. If interrupted or the receipt differs, check the number in QuickBooks before trying again. Tested with simulated responses only.

## Add people from Linear

In Professional → Planner → Capacity → Add person choose From Linear. Use a read-only personal API key for a one-time [Linear workspace](https://linear.app/developers/graphql) lookup. Chrona sends only the query, key and [page cursors](https://linear.app/developers/pagination) to api.linear.app. It requests workspace and display names, IDs and account flags. It discards the key and excludes apps, guests, inactive accounts, the current user and unusable names. A partial response or more than ten pages of 50 users stops the import.

Review the workspace and search the list. Selection persists across searches. Repeated names and existing people are disabled. Add selected stores only the chosen display names and hashed identity keys alongside local staffing defaults. Each new person starts with eight hours per weekday. Edit availability and costs on the capacity page. The 100-person limit includes this Mac. Importing people never invites them, grants access or changes reported hours. Existing local edits survive a new check. This covers the people setup in [Rize’s Linear integration](https://docs.rize.io/integrations/linear). Tested with simulated responses.

## Inspect saved task time

Professional → Tasks shows the newest saved entries first. Each duration is limited to the selected period. Editing opens the full original entry. Combined time subtracts overlap with recorded app use. The current timer enters the list after it stops. Switching periods cancels the old calculation. Refreshes in the same period keep the number of rows you have expanded.

## Combine a project with an app, category or tag

In Ask Chrona try “Safari in project Design yesterday”, “Category Development without a project last week” or “Compare tag Studio in project Atlas today vs yesterday”. Portuguese examples include “Safari sem projeto ontem” and “Etiqueta Studio no projeto Atlas esta semana”. Use your own project and tag names. The project comes from the recorded visit. Tags and categories reflect the current app list. Follow up with “And yesterday?” or open the chart and source list to keep both filters. A zero comparison means visible activity was recorded but none matched. An empty period cannot be compared.

## Suggest a file or meeting label

Try Suggest task from this tab in the [optional browser timer](BROWSERS.md#professional-timer). A supported board, design or meeting adds a service name to the draft. Review the task and project before starting. No document key, meeting code, file title or URL is extracted into the task. The button does not join meetings, check attendance or start a timer automatically.

## Ask about a range of dates

Use the calendar beside the question field to insert dates after a subject such as “Top apps”. Review the text and press Ask. If the field is empty the first question asks for total time. Subsequent date-only questions keep the previous subject.

You can also type “Top apps from 2026-03-07 to 2026-03-09” or “Tempo total de 2026-03-07 até 2026-03-09”. Both dates are included, with local day boundaries. Use dates through today and one period per question.

## Check each balance challenge day

In Personal → Memories turn on personal medals and streaks. Choose the challenge length and your limits, then open Review days. Each completed day shows recorded time and time in apps marked Distracting. See which limit was exceeded or whether there were no records. A day without records breaks the streak and earns no credit. The streak can extend beyond the challenge window. Changing either limit reuses the daily totals. Saving a share card omits the list of dates and individual durations.

## Schedule timers together

In Professional → Tasks → Compare with Calendar, read one day. Choose Schedule several when at least two future occurrences are available. Choose a project or No project and check the events to schedule. Review the total duration and any conflicts. Chrona checks the whole selection against the current queue when you confirm. If a time has passed, a project disappeared, intervals overlap or the queue would exceed 20, nothing is added. Adjacent time slots are allowed.

Each event follows the [single occurrence rules](#schedule-a-calendar-timer-once). These timers are non-billable. Chrona only reads Calendar and keeps the queue in memory. Cancel an individual item or confirm Cancel all to remove the pending timers you reviewed. A timer that already started keeps running.

## Review task estimates

In Professional → Planner, choose Open or Done and filter by workspace or search. Select Estimates, then Project or Client. Expand Tasks to see the linked time and estimate for each task. These estimates follow the current list across all dates. Only tasks assigned to this Mac count. Chrona uses saved entries linked by task ID and skips a running timer.

An open task contributes its unused estimate or its overrun independently. A 30-minute overrun on one task leaves the remaining work on another unchanged. For completed work the mean error is the average absolute difference between logged and planned time per measured task. Untracked completions appear separately and never lower that average.

## Inspect individual days in the forecast

Use Professional → Planner → Capacity to switch between a calendar week and month. Today returns to the current period. Expand Daily breakdown for each person to see days over capacity even when the period as a whole is below capacity. A dash in Logged means the day is still ahead or the person has not reported hours. Saved work and scheduled blocks crossing midnight are split by local day. Capacity is the configured total for the entire period. A positive balance can include unused time from days already past.

## Compare a daily cap with a percentage

In Intelligence → Simulations, choose the entire dashboard selection, an app, a category or a tag. Set the number of future active days, percentage and daily limit. The projections are independent. The percentage applies to all targeted time. The cap only removes usage above the chosen minutes on each observed day, then scales the average excess to the requested horizon. No notifications or limits are set.

The sample includes days with eligible activity in the current selection even if the chosen target had no use on one of those days. It excludes days without observations, ignored apps and private activity. The lifetime, year and historical comparison use the same filters in the current history. The historical reference uses as many complete calendar days as the active-day sample and ends at midnight six months ago. Partial days and missing records can skew these comparisons.

## Review distraction sequences

In Intelligence → Attention, open Review longest sequences under Before a distraction. Use the arrows to move among up to 20 stretches with at least 10 minutes of recorded time in apps you rated distracting. Each stretch shows the time attributed to each app and the immediately preceding and following apps when present in the current selection. A gap of at least a second, ignored activity or private activity separates sequences. The duration sums recorded time only. These sequences describe app switches and do not establish their cause.

## Create a GitHub issue from a task

In Professional → Planner, choose Create issue → GitHub on an open, unlinked task. Enter the repository as owner/repository. Use a fine-grained token limited to that repository with [Metadata read](https://docs.github.com/en/rest/repos/repos#get-a-repository) and [Issues write](https://docs.github.com/en/rest/issues/issues#create-an-issue). Check repository reads metadata without sending the title.

Review the destination, visibility and shared title of up to 175 characters. Acknowledge who can read it and choose Create on GitHub. Public titles are visible to anyone. GitHub can notify subscribers. Chrona rechecks the repository and task, sends only the reviewed title and links a confirmed issue using its import identifier. The local title stays unchanged. The token is discarded. Changes at the provider between checks remain possible. Stop waiting cannot recall a request. Check GitHub before retrying if a result or local link is uncertain. Tested with simulated creation responses.

## Remember one public repository

In Professional → Planner → Import → GitHub Issues → Connect, enter owner/repository, leave the token blank and opt in to Remember public repository on this Mac. After the first successful check, Chrona saves the path, a grant identifier, the device identifier and the next check time. The path can point to a different project if a repository is renamed or replaced. Check the source before importing. No issue titles are saved until you import them.

Automatic checks are at least an hour apart, including after a network failure. They need an open and unlocked Professional dashboard with tracking active in an eligible app. Closing, pausing or locking drops live results. Reopening can resume checks once due. Select Review results to choose tasks and fields. One source can be monitored at a time. Disconnect in Planner or revoke in Permissions to stop future checks. Already imported tasks remain in your history.

## Inspect the daily sample

In Intelligence → Simulations, choose Review days and apps. Select a date to see the actual time, excess over the daily limit, savings from a proportional reduction and contribution by app. The two savings estimates are independent. Above limit only hides days at or below the chosen cap. A zero is an observed day without matching activity. The list omits days with no eligible observation.

## Save a simulated daily limit

Choose Set a daily limit in Intelligence → Simulations. Review the mode, filters, minutes and optional separate amount on days off. The count includes days reaching the exact threshold. Simulations show excess only above that threshold. Save limit adds the reminder to Goals in this mode only. Alerts follow your notification and time-off settings. No apps are blocked.

A saved selection follows current app categories and tags. An app must match both the dashboard filter and the chosen target. Private and ignored apps are excluded. The same criteria apply when interpreting past activity. Revisit Goals if your categories change. Existing goals keep their previous meanings.

## Change a goal without recreating it

In Goals, filter by Goals or Limits. Use Add goal or limit and Choose to search eligible apps or categories. Edit changes the duration and optional separate off-day minutes on the current item. A change keeps the target, period and goal identifier, including a limit created in Simulations. Existing notifications for the current period are not repeated. Remove asks for confirmation and leaves usage history intact. If a Personal goal powers an enabled shortcut, disconnect the shortcut in Rules before changing it.

## Create one task in Asana or ClickUp

In Professional → Planner, use Create issue on an open, unlinked task. Choose Asana or ClickUp, enter the destination ID and token, and edit the outgoing title. For Asana use [project read access](https://developers.asana.com/reference/getproject) and [task write access](https://developers.asana.com/reference/createtask). For ClickUp use a personal token with access to the [list](https://developer.clickup.com/reference/getlist) and permission to [create tasks](https://developer.clickup.com/reference/createtask). Chrona asks ClickUp to enforce required custom fields.

Check the project or list, its parent and the title. Creation is a separate action. People with access may receive notifications. Notes, time records and client fields stay local. Closing cannot undo an accepted request. Review the provider before retrying an uncertain result. A confirmed task is linked to its import key when the local task is unchanged. Otherwise use the confirmed ID to locate it. Revoke tokens at the provider. Live accounts still need verification.

## Compare phases by daily change

In Personal → Journal → Phases, choose phases A and B and use Swap to reverse their order. Daily change shows the average per calendar day in each phase and the signed difference B minus A. Switch between Categories and Applications. The largest changes appear first, including apps seen only in one phase. Averages include unrecorded days and partial days. Private and ignored activity is excluded.

## Reuse a browser timer draft

In the paired Professional popup, save up to eight [browser favorites](BROWSERS.md#favorite-tasks). Each one holds a task and optional project. Filling a draft leaves the timer stopped until you choose to start it. Favorites are plain text in the local browser profile or session-only in Firefox inline. Forget the pairing in that profile to clear them.

## Check your goal history

In Goals, choose History on any goal or limit. Review the last 7, 30 or 90 complete days, 4, 12 or 26 weeks, or 3, 6 or 12 months. Each row shows recorded time and the applicable target. The vertical tick marks the target on a shared scale. Filter the list to missed goals or limits reached. The percentage always covers the whole selected range.

This is a retrospective using the current goal, workdays, focus duration, app metadata and time off, including periods before the goal was saved. A goal succeeds at or above its target. A limit succeeds only below it. Full breaks and periods without recorded activity are excluded. A partial break removes its time while leaving the weekly or monthly target intact. Scoped limits require some eligible activity, even if the selected apps have zero use. Personal and Professional use separate histories.

## Check a change in repeated work

In Professional → Timesheet → Hours → What could I automate?, choose Compare before and after for a task recorded on at least four dates. Change the first recorded day of the later period, leaving at least two recorded dates on either side. The cards show time per entry, counts and totals by start date within the current selection. The observed change appears alongside the hypothetical percentage.

The estimate multiplies the difference between averages by the later number of entries, then deducts setup once. It can be negative even with a shorter average. Scope or task complexity may have changed too. This comparison cannot establish what caused the change.

## Create one task in Todoist

From an open, unlinked Professional task in Planner choose Create issue → Todoist. Enter the project ID and API token. Review the outgoing title. Remove any @ characters because [Todoist](https://developer.todoist.com/api/v1/) may turn text into labels. The project lookup shows its name, ID and reported sharing status. Check who has access before confirming.

Chrona rechecks the destination and local task, sends only the project ID and title once, and links a matching open task by its import key. The token stays in memory. If the result is uncertain, check Todoist before trying again. No background writes.

## Create a linked Notion page

In Professional → Planner, choose Create issue → Notion on an unlinked open task. A connection needs read and insert access to the selected [Notion data source](https://developers.notion.com/reference/data-source). Use its ID, which can differ from the parent database ID. Review the source, database, title column and outgoing title. Chrona supports regular database tables with one title property.

Confirm to recheck the destination and [create a page](https://developers.notion.com/reference/post-page) with the title only. Chrona links a matching receipt for future imports. Notes, time, and client fields are excluded. If the request outcome is unknown, check Notion before trying again.

## Remember a protected planning connection

In Professional → Planner → Import → Connect, enter a read token for the displayed service. Choose Encrypt connection on this Mac, set a separate password of at least 12 characters and confirm the hourly checks. This is optional. Use a token with the narrowest read access available. Chrona verifies the initial request before saving the connection. The provider name and next check remain visible. The destination and token are encrypted together using the backup encryption format in the local Professional database. The password is never saved. This slot is shared with the optional public GitHub repository.

Unlock in Planner to resume after restart, lock, pause, dashboard closure or a failed check. Unlocking respects the next eligible time. During active use Chrona checks at most hourly, holds results in memory and waits for you to review any changes. Lock clears the current session. Disconnect or revoke in Permissions removes the grant without a password. Do this if you forget the password. To invalidate the token itself, revoke it with the service. The connection stays out of history exports and is removed on restore, history clearing or transfer to a portable store.

## Compare two local measurements

Settings → General → Local diagnostics keeps the newest two completed measurements on screen. Choose one or five minutes and measure twice with comparable workloads. Compare measurements shows timed checks per minute separately from other checks such as app changes. CPU and memory cover the Chrona process across modes. The daily query uses the selected history and runs after CPU sampling. Power and charge describe the whole Mac at each endpoint. A warning flags differences in power source, sampling policy, Low Power Mode or thermal pressure. Changes between endpoints can go undetected.

Copy metrics puts the visible comparison on the clipboard as tab-separated text. It excludes application names and activity records. Clear results removes the displayed measurements.

## Review up to 500 remote items

In Professional → Planner, select the longer read for a one-time review of up to ten pages of 50 tasks or projects. GitHub, Notion, Asana, Linear and Todoist start with five pages. ClickUp already requests up to five pages of 100. Switching the limit does not increase the frequency or size of background checks. Review the proposed changes before saving.

## Identify editors by Mac document formats

When an app lacks a known category, Chrona can now follow the [document types declared in its bundle](https://developer.apple.com/documentation/bundleresources/information-property-list/utexportedtypedeclarations/uttypetagspecification) to recognize formats for development, databases, music, design, video and productivity. Only formats declared for editing count. Conflicting categories remain available for manual review. This reads the app’s metadata without opening your documents or replacing your choices.

## Find items during import

In Professional → Planning → Import, type one or more words in Title or project. Match an incoming project or title, including a task’s previous title when reviewing changes. Select results and Uncheck affect only visible new items. Reveal hidden selections clears the search without losing your choices. Switching between new items and changes resets the search. Review the selection counts on both tabs before applying them together.

## Send a time entry to a Zap

In Professional → Tasks, open Share beside a saved entry and choose Review for Zapier. Paste the private [Catch Hook URL](https://help.zapier.com/hc/en-us/articles/51051555581581-How-webhooks-work-in-Zapier) from a Zap you control. Only the standard HTTPS catch path on hooks.zapier.com is supported. No requests occur during preview. Review the full entry even if your current date range clips it. Its UTC start, duration in milliseconds and billing flag accompany the event name. Task title and project require separate choices. Tags, team and local identifiers stay on this Mac.

Confirm the destination and connected actions before choosing Send once. The review is single-use. Chrona records access scopes without retaining the URL or payload in the log. Check Zap History before repeating an uncertain delivery. Acceptance does not confirm downstream actions. Cancel to discard the review and disable the Zap in Zapier to stop its actions.

## Atlas on long histories

Atlas prepares extra data for the chart you open. Switching periods or leaving the view cancels outstanding work. The app race builds 181 frames only when selected. Compare periods reads app and category totals for the reference dates directly from the selected history. The Values list and image export wait for that comparison to arrive.

## What changed between two periods

In Atlas → Compare periods, select the end of the reference period. Both sides cover the same number of calendar days. Compare apps or categories and choose Most time, Largest increases or Largest decreases. Green shows your selection and purple shows the reference period. A positive change means more recorded time in your selection. Total change always includes the whole selection. An empty period means no time was recorded. Open Values for exact durations and every match. Leave masking enabled to replace names with numbered labels in the exported image.

## Draft time for messages, mail and appointments

Open the Professional browser timer on a supported page and choose Suggest task. The [browser guide](BROWSERS.md#professional-timer) lists recognized services. The extension uses a generic label for these pages. Add any details you want to keep and choose Start. An unrecognized path leaves the draft unchanged.

## Reading order in review sheets

The local accessibility script checks that destination, controls and confirmation appear in the expected order in selected previews. Use the Mac’s VoiceOver to verify spoken output and navigation preferences separately. The ordered checks include connection passwords, Planner searches, Zapier exports and Atlas comparison values.

## Timer drafts for internal sites

In the optional browser timer, save an exact site with a task in [Favorites](BROWSERS.md#favorite-tasks). This works with regular HTTPS tabs on sites without a built-in suggestion. Click Suggest task to fill an empty draft. The browser holds the hostname with your favorite. The timer receives only the reviewed task and project alongside its normal command metadata.

## Stop an extension timer on browser exit

In Professional → Settings → Integrations → Browser extensions, enable Stop new browser timers when the browser quits. This applies only to new timers started with the extension. Quitting the originating browser process saves its timer. Closing a tab, closing a window or exiting a different browser leaves it running. Disabling integration hands control back to Chrona. No domain permission is needed.

## Launch a Professional work session with a browser

Under Settings → Integrations → Timers by app → New automatic timer, choose Safari, Firefox, Chrome, Edge or Brave, then enable Start a work session on launch. A fresh browser process must become the tracked foreground app within ten seconds. Its non-billable task can continue in other eligible apps. Foreground reports always attribute app time to the actual active app. The session ends on quit of the originating process, Stop, idle, lock, pause, an untracked app or a private period. Existing timers take priority. Switching back after stopping does not count as a new launch.

This setting needs no extension or URL access and cannot detect a browser's private windows. Pause collection or exclude the app for privacy. Review and revoke the rule in Integrations or Privacy. The separate Stop on quit preference applies only to extension starts.

## Compare workdays with days off

Open Personal → Weekends and choose By app or By category. Each column divides the recorded duration by the count of active days in that group. An app can have zero use on an active day. Dates with no activity are excluded. Compare the days off column against workdays, with the largest differences first. Values use hours, minutes and seconds. Use More or Less to filter by direction or search for a name without changing the denominators. Configure workdays in Settings. Both groups need at least one active day.

## Explore individual days off

In Weekends, Daily activity shows up to 31 calendar days per page. Blue bars are workdays and green bars are days off. A gray mark means there was no record. Browse earlier or later pages without changing the comparison above. Open Daily values for dates, day types and durations. Click a day or press Return on the selected bar to open Timeline. Drag or extend a selection with Shift and the arrow keys, then use Return for the keyboard selection. The comparison updates to the selected range. Escape cancels a keyboard range.

## Send one planned task to a Zap

In Professional → Planning, use Share task → Review for Zapier. A [Catch Hook](https://help.zapier.com/hc/en-us/articles/51051555581581-How-webhooks-work-in-Zapier) receives one `chrona.planned_task` event with the open or done status. Choose the task title, project, local due date and estimate in minutes individually. The review shows the exact JSON. Internal identifiers, comments, checklist, team, attachments and recorded hours stay local.

The same single-use confirmation and delivery safeguards apply as for a time entry. An edit or deletion invalidates the draft. The receiving Zap may take further actions. Check Zap History before retrying an uncertain delivery.

## Export a planned task to Calendar

In Professional → Planning, open Share task → Export to Calendar. Keep or remove the all-day deadline and select up to 100 scheduled blocks. Use task title is off by default. The event label shows what will be included. A deadline leaves the calendar free, while blocks reserve time. The [iCalendar file](https://www.rfc-editor.org/rfc/rfc5545.html) uses the local due date, UTC block times and fresh event identifiers. It leaves projects, notes, attendees, local IDs and reminders out.

Save to a private folder, then [import the file in Calendar on Mac](https://support.apple.com/guide/calendar/icl1023/mac). Select the intended calendar. Each export is an independent copy. Repeated imports can duplicate events. Chrona does not read or edit your calendars in this workflow.

## Review GitLab.com public issues

In Professional → Planning → Import, choose GitLab Issues and Connect. Use the numeric ID of a public project on GitLab.com. The [project issues API](https://docs.gitlab.com/api/issues/#list-all-project-issues) receives a read-only request for open, non-confidential issues. No token is accepted. Review up to 250 records or choose ten pages for up to 500. The temporary watch uses five pages per check, at most every 15 minutes for two hours. Pause, lock or close the dashboard to disconnect.

Review numbers, titles, due dates and estimated minutes. Positive estimates round up to the next whole minute when necessary. Descriptions, comments, actual hours and confidential issues stay out of the result. Only confirmed rows or changes are applied. A JSON array from the same endpoint can also be reviewed offline.

## Remember a public GitLab project

In the GitLab Issues connection, select Remember public project on this Mac. Review the project ID and choose Save and check hourly. While tracking is active and the dashboard is open, the next eligible check runs at least one hour after the last attempt. A restart preserves the schedule and project ID. Review incoming changes before saving them. Disconnect in Planning or Settings → Privacy. The hourly option shares one connection slot with other planning checks.

## Explore an app’s journey

In Personal → App journey search with any combination of app name, ID, category or tag. Sort by duration, first or most recent use, active days, returns or longest gap. Each chart uses the same time axis with an independent vertical scale. Choose a bar or drag a range to open the filtered Timeline. Use the arrow keys, Shift and Return for a keyboard range. Use First, Last and Return dates to visit individual days. A return requires at least one whole calendar day without recorded use. Profile opens the app’s statistics. Explore filters Overview.

## Changing the dashboard period

Switch periods or open a different report while a long history loads. Chrona stops the previous calculation in batches, including chart preparation and time spent splitting unusually long sessions across hours. The dashboard only displays the current request.

## Reproduce energy and idle measurements

Build the app and run `python3 scripts/profile-runtime.py dist/.build.noindex/Chrona.app --seconds 65` to compare the menu and dashboard with one mode or both. It reads the synthetic process’s CPU, physical footprint, energy and wakeup counters. The power source is recorded at both endpoints. Missing or unchanged energy counters give no estimate.

For the actual timer on this Mac run the same command with `--idle`, then with `--idle --no-adapt`. Both checks use the live power source and disposable histories. The script exercises a minute-long idle threshold and verifies the recorded start and end even when the poll occurs later. The trace uses synthetic input. It never reads actual foreground events or changes your settings. Thermal pressure or Low Power Mode can still force the slower schedule.

## Check Chrona’s own power use

Local diagnostics shows the estimated average power in milliwatts and interrupt wakeups for the Chrona process, including both modes when enabled. The battery percentage refers to the entire Mac. Unavailable measurements appear as a dash. Choose a minute or more with a similar workload when comparing readings. The counters are read only when you measure.

## Dates behind an app’s history

Use Longest streak in App journey to rank apps by consecutive days with recorded activity in the selected range. Click a streak to open that interval. When the most recent streak differs, both are shown. The earliest streak wins a tie. Expand Return dates to see how many complete dates have no recorded activity before each return. Values lists precise durations and unobserved intervals, newest first. Select an interval with the arrow keys and use Open in Timeline to see that app alone.

## Create a GitLab issue from a task

In Professional → Planning → Create issue → GitLab, use the numeric ID and a short-lived [project access token](https://docs.gitlab.com/user/project/settings/project_access_tokens/) with the api scope and permission to create issues. Chrona supports the standard glpat- prefix on GitLab.com. Checking sends the token to GitLab.com to read project metadata. It stays in memory for this review. Change the proposed title locally and confirm the full destination and visibility. Assume that anyone can see a public project’s issue.

Create on GitLab rechecks the project and task, then sends just the title to the [issue endpoint](https://docs.gitlab.com/api/issues/#create-an-issue). A successful link prevents reimporting the issue as a second task. A lost response can leave the issue created but unlinked. Check GitLab before trying again. Public import and hourly review continue without a token.

## Review uncategorized apps in groups

In Applications choose Review categories. Search by name, ID, tag or suggested category. Filter by confidence, missing suggestions, manual choices or current selection. Categorize visible assigns a fixed category to every matching row, including apps with no suggestion. The checkboxes decide which changes to keep. Other selections survive filtering. Choose Review selection to see the full list, then Apply to update this mode’s history. Cancel discards the pending changes.

Chrona recognizes additional document formats that an app declares it can edit. It checks modern type identifiers first, including inherited declarations and MIME tags. Legacy MIME and extension lists are used only when the modern key is absent. Conflicting categories stay unresolved. No documents are opened.

## Explore recorded intervals

In Personal → Explore, select a bar or drag across bars in the weekly review or Chrona Wrapped. Timeline opens the entire selection. Use Values for exact durations, choose a category, optionally hide intervals with no activity, then select a row and press Return to carry that category into Timeline. The current period ends at today. Long ranges group by calendar month. Explore keeps aggregates for comparisons and releases individual rows before loading the earlier period.

## Log a saved entry in GitLab

In Professional → Tasks, open the share menu on a stopped entry and choose Review for GitLab. Enter the numeric GitLab.com project ID, issue number and a short-lived personal token with [api access](https://docs.gitlab.com/api/graphql/#authentication). Check the issue, project visibility and account. Only open, non-confidential issues are supported. Imported tasks must match their original GitLab issue. The token stays in memory only.

After you opt in and choose Create time entry, Chrona verifies the destination and saved row again. It sends the global issue ID, the original start and duration rounded down to whole seconds, and the fixed summary “Chrona”. Review the complete saved entry even if the displayed period is shorter. Entries from one second to 30 days are supported. Check the issue for existing work first. Chrona keeps the last 1,000 attempted entry ID digests in this Professional history, including uncertain deliveries. It cannot detect time logged elsewhere. Check GitLab directly after an interruption. Clearing history or restoring an archive removes these local safeguards.

## A day beside the month

In Professional → Planner → Calendar, choose a date to compare the schedule with saved time in order. Each card includes a project, a type and a duration. Use the previous and next day buttons to cross month boundaries. Select a scheduled card to open its task or use its menu to move the block or draft a time entry. Select a logged card to edit the original saved entry, including any time outside the selected day. Running timers appear when stopped.

## Keyboard controls in the planner

Tab to the calendar grid. Press Left or Right for the adjacent day, or Up or Down for the adjacent week. The highlighted date moves across periods. Each date also remains individually accessible with scheduled and logged totals.

## Review time left in scheduled blocks

In Professional → Planner → Calendar, select a day and choose Review unlogged time, or choose Log time from one scheduled block. Check the exact times against the work you actually did. The list excludes other people's blocks, time already logged in any workspace, the running timer and future time. No entries are selected initially. Refresh when the selection is empty to update the cutoff. Edit opens one draft separately. Save selected records up to 200 intervals as non-billable work, retaining task links, teams and tags. A changed plan or a conflict prevents the entire batch. App usage stays independent.

## Compare weeks

Open Personal → Explore → Weekly review → Compare weeks. Choose a category or all activity. Each row pairs the same day of the week with the previous week. Select a duration on either side to see its sessions in Timeline. A zero indicates other categories were recorded on that day. Missing history gets no change estimate. The average daily change uses only matched days and requires at least four pairs.

## Review profitability by outcome

In Professional → Timesheet → Financials, choose a group in Profit and margin. Sort by the most time, highest revenue, or highest or lowest profit or margin. Use Lowest profit to find losses first. Missing estimates appear last in either direction. A zero-revenue row can have a loss even when its margin is unavailable. Changing the order leaves the total and fixed fee allocation unchanged.

## Compare two periods by hour

Choose Personal → Explore → Time Machine. Set A and B and open Hourly details. Each row shows the total at that local clock hour across all days of each period, followed by B minus A. Hours repeated at a clock change contribute twice. A period with no activity is labeled separately. Choose any active hour and Compare apps to see the largest changes first. Select a category to narrow the comparison. All hours returns to the selected time.

## Continue a daily outcome

In Personal → Daily review → Coach, choose Past outcomes. Look back 7, 30 or 90 local days before the selected day. The completion rate counts only days with a saved outcome. Open only narrows the list and keeps the overall rate. Select a row and choose Reuse to copy its text into a blank draft. Completion starts unchecked. Save the new outcome explicitly. The earlier one remains unchanged.

## Review Jira Cloud issues

In Professional → Planning → Import, change the source to Jira Cloud. Connect accepts a site such as example.atlassian.net and one to ten comma-separated issue keys such as APP-12, APP-38. Each [Get issue](https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issues/#api-rest-api-3-issue-issueidorkey-get) request goes to that site with a field filter. Issues must be visible without signing in. A missing, moved or inaccessible issue stops the batch. No credentials or recurring connection are used. Chrona keeps no description, comment or time spent from the response.

For offline review, choose a v3 issue JSON file or a page with an issues array. Include id, key, self, summary, project key and status category. Open, unresolved issues provide a task title, project key, optional due date and optional original estimate rounded up to minutes. The stable match uses the site and numeric issue ID. Review new tasks and field changes before applying them. File import can also use the separate local feed controls.

## Bring time entries into Professional

In Professional → Timesheet, use Import time next to Add time. Choose a local UTF-8 CSV for one person, separated by commas or semicolons, up to 4 MB, 100 columns and 2,000 records. The file can come from Chrona Timesheet with start_utc and end_utc. For a [Toggl Track](https://support.toggl.com/en-us/article/editing-and-uploading-a-csv-file-bk155h/) or [Clockify](https://clockify.me/help/reports/exporting-reports) detailed export, include English headers Start date, Start time and either End time or Duration in clock format. Include End date when a task crosses midnight. End times take precedence over duration. Duration and Duration (h) accept hours and minutes with optional seconds. Choose the date order and source time zone. Use UTC timestamps for local times repeated during a clock change.

Descriptions become work titles. Task or Title is used if Description is absent. Unnamed rows use a generic label. Exact project matching, billable flags and labels are optional and off initially. A default project applies to unmatched names. The preview shows the effective values in this Mac's time zone. Skipped lists invalid records, overlaps, future intervals and work after the start of the running timer. Within the file the earliest valid start wins, then the first record in file order. Only selected rows become manual work entries. Import ignores dashboard filters and never creates Personal activity, projects, rates, invoices or payments.

## Undo a time import

After an import, check the entry count, dates and exact duration above Timesheet. Those dates can fall outside the selected reporting period. Use Undo import and confirm to remove this batch together. Editing, deleting or invoicing an imported entry blocks the entire undo. Unrelated entries stay intact. Dismissing this summary, leaving Timesheet, locking history or completing another import discards the receipt. No undo file is stored.

## Find a CSV time zone

For local timestamps, choose Find beside Source time zone and search the Mac’s zone identifiers by city or region. Typing São Paulo or sao paulo finds America/Sao_Paulo. If several matches remain, select a row before choosing Use time zone. Back leaves the previous value intact. Dates use the rules for the selected region at the time of each record. Ambiguous and nonexistent local times still appear in Skipped.

## See which days made up an app’s peak hour

Open an app under Applications. Select any nonempty bar or Explore peak hour. Usage by date shows every recorded occurrence, with its local time zone, exact duration, session count and the share of the available hour. Switch between most recent and most time. On clock change days, repeated hours have separate rows and count as one active date. Select a row to open that hour in Timeline with just this app selected.

## Compare how your days felt

In Personal, open Daily review and select Rating history. Choose all day, morning, afternoon or evening and a window of 7, 30 or 90 days. Current includes the date selected in Daily review. Previous covers the same number of local calendar days immediately before it. Each chart runs from oldest to newest. Each mean uses just its own recorded ratings on the five-point scale. An empty date stays empty even if another period or measure has a rating. The table lists rated dates starting with the most recent. Select a date to return to Daily review with that period selected.

## Compare activity across ratings

In Personal, open Daily review, Rating history, then Compare activity. Pick a rating and a date range. Each column shows a daily average for one score group. The day count shows how many rated days had visible activity. Only completed local calendar days qualify. Morning runs from midnight to noon, afternoon from noon to 18:00 and evening from 18:00 to midnight. The day’s rating is independent of these three periods.

Ignored apps and private activity are excluded. A recorded day with no time in a category contributes zero for that category. A day with no visible activity or no rating for the chosen measure contributes nothing to the average. A dash means no qualifying days. The comparison describes your records and cannot explain what caused a change in mood, energy or perceived time quality.

## Optional day controls

From the menu choose Pause → Until date and time for a custom deadline. It applies only in the current mode. Scheduled hours and privacy rules still apply. An active task stops and is saved.

Under My routine → Week, Apple Reminders requests permission only when you choose lists. Select lists and request incomplete items. Chrona uses [EventKit's scoped predicate](https://developer.apple.com/documentation/eventkit/ekeventstore/predicateforincompletereminders%28withduedatestarting%3Aending%3Acalendars%3A%29). Confirm a recurring block to keep it. Disconnect or collapse to discard the temporary list. System access can be revoked in macOS Privacy & Security.

In Professional Tasks, read a calendar day on demand. Start a separate timer for an ongoing event, draft a local plan or review unlogged intervals. Saving a task updates suggested intervals without reading Calendar again. Re-read to fetch changed events. No calendar or reminder writes.

## Professional timers and filters

The [Toggl desktop workflow](https://support.toggl.com/en-us/article/toggl-track-desktop-app-for-macos-1669b8x/) informed two independent options. Choose a focus project in the menu or under Focus. It overrides the ordinary app project during the round only. Pausing, taking a break and stopping restore the normal rules. No task is created and private apps remain anonymous. Edit a running task's name, team, tags, billing status and unlinked project without restarting the timer. The latest saved checkpoint is preserved.

The Hours and Export tabs accept team and tag filters. These are local labels, not shared accounts. Financials and invoices use workspace, client and project filters only. CSV omits team and tags unless selected separately. Idle review and repeated timers preserve them.

## Learning, hobbies and goals

My routine → Practice can start a new habit or attach quarterly or annual hours and milestones to an existing habit. Schedule opens the weekly block editor. A goal uses the higher of manual and related app time for each day. Only enable additional offline time for separate activities. Neither setting adds sessions. Removing the goal preserves check-ins. Deleting the underlying habit removes its practice settings too.

The estimate uses the last 28 complete days in the selected period, starting no earlier than the habit. It requires three active days. Zero days count toward the pace. Rest days and planned breaks are excluded, including future rest dates. The forecast starts on the next day, stops at the end of the period and uses only visible apps and retained history.

## Weekly planning

In My routine → Week, add or edit the blocks that repeat on chosen weekdays. Last week opens an automatic review against the current plan. Coverage divides matched time by elapsed scheduled time. Missing time and other app activity remain distinct. Future slots never lower the score. Optional weekly notifications include matched and scheduled time when unlocked. Historical comparisons use the current schedule.

Time off includes both selected dates. These days suspend recurring blocks, scheduled Personal notifications and time-based goal progress while preserving actual time, activity reports and manual check-ins. They have no effect on Professional. Remove a break to recalculate using the retained activity.

## Personal journal

Open Journal → Day to create a draft. The outline uses only retained visible app names and times. A gap of five minutes splits blocks. All missing time, including shorter gaps, is excluded from active time. A draft becomes a record only when saved. Notes attach to intervals from the day or timeline, including gaps. Memories shows custom milestones alongside automatic ones. A category can be suggested as a returning interest after two earlier days of at least 15 minutes and a gap of at least 30 days below that threshold. Dismiss a suggestion without altering the underlying data.

Search shows the first 50 matches across saved text, visible app names, categories, tags and project names. Try “When did I start learning Swift?” or “Quando comecei a aprender Swift?”. A first recorded match does not establish the actual start date. Compare phases by active time, daily average across all covered dates, recorded days, focus, switches and leading category.

Capsules appear on their opening day and hide their text in the interface until then. They are not separately encrypted. Full Personal backups include all journal entries, even unopened capsules. Use a password to encrypt a backup. Period queries, MCP and Mac session sync omit the journal. Retention removes entries starting before the cutoff, including future capsules created before that cutoff. Clearing history deletes the journal.

## Window layout

Click the Chrona symbol or press Option-Command-S for an icon sidebar. Press the same keys to reveal names again. Below 960 points, names open in a popover. Command-K searches all pages in the current mode. At wide widths, the overview ranks hours by recorded time across the current selection. On the activity plot use Left and Right, then Return to open an interval.

## Power

Battery adaptation is on by default and optional in each mode. It reduces periodic idle, context and media checks. App switches still arrive through the workspace observer. Low Power Mode or thermal pressure always use the slower cadence. Power source checks reuse the existing tracker cycle.

## Database and cleanup

Settings → Data shows allocated database space, reusable pages and changes in used space across up to 30 readings on different days when opened. Journal and backup files are separate. Choose a retention period to preview the number of rows that would be deleted or truncated, removed time, and affected check-ins or tasks. Previewing does not change the policy. Apply saves the policy for automatic cleanup. The financial ledger and plans remain. Removing sessions can free database pages for reuse without shrinking the file.

## Menu and floating panel

In Settings → General, customize each mode independently. Choose whether to show activity, total time, the active app, focus time and controls, as well as zero to five top apps. Pin up to three shortcuts. The Professional task control remains visible while a task is running. The floating panel has compact, wide and two-row layouts and can show session length, today’s total, today’s focus or an active Professional task. The active app’s name is optional. Dashboard protection hides metrics. Restore defaults resets only these controls.

## Personal routines

[My routine](routine.png) is a Personal-only page. Choose a day. Set a block name, category or any app, start, end and repeating weekdays. To end at midnight use 24:00. Split overnight plans into two blocks. Changes affect the recurring template for all dates. The lower track uses saved foreground sessions. Hours without a record stay blank, including the future. The time matching a block is the recorded overlap with the chosen category. The comparison honors the actual local day length.

[Habits](habits.png) stores one daily minute total per habit, including activities away from the Mac. Select any calendar square to review it. You can replace or remove the total. Planned rest days do not score or break a streak. The seven-day rate includes today and excludes rest days. The open day does not break a streak. Long-term goals count the minutes entered through the selected date. Budgets allocate at most 24 hours per day across categories. They compare recorded Mac time only. Daily goals and limits can have separate targets for configured days off. Memories offers challenges over the last 7, 14, 30 or 90 complete days.

Personal plans and check-ins appear in full backups. They are excluded from MCP, period history queries and Mac session sync. Clearing history removes habit logs and rest dates while keeping habit definitions and plans.

## Local insights

Open Patterns in My routine for today's estimate. It adds the range of remaining usage over the last eight matching weekdays to today's recorded use. Missing days are excluded. Three samples are required. Focus ranks divide sustained time by the number of active matching weekdays. Changes compare paired active days two weeks apart. The habit comparison shows the middle first-use time (earlier middle for even counts) and average interruptions per recorded hour. This is a comparison of days, not a guess about when a habit happened.

Only free slots are proposed for the current weekday. Acceptance adds the weekly block. Dismissal hides this hour for 14 days. Leaving a suggestion viewed for ten seconds unanswered reduces its weight and hides the hour for three days. Decisions are local and resettable. No suggestion notifications. Ask Chrona compares app, category or total use with the previous day, week, month or three months ago. The cutoffs match the shorter period.

## Wrapped and Memories

Open Explore → Chrona Wrapped to compare the selected calendar week, month, quarter or year to the previous year. Weeks use a 52-week shift for the same weekdays. The earlier period stops at a comparable time for unfinished periods. The app lists show differences in the histories, including possible gaps. Category shifts use percentage points. Choose a work category and a leisure category for a comparison. Habit success excludes open days and rest. The preview shows the dates and aggregate totals before a local PNG export. There is no automatic sharing. Memories compares the top three categories for each recorded year and lists manual habits separately.

## Day map

In Daily review, open [Day map](day-map.png) to select an hour using the ring, the bar chart or the keyboard-accessible picker. The dial scales to the actual day length. The radar compares the six largest categories using the largest one as the scale. Selection also filters the list of app transitions. The focus calendar shows the longest portion of a qualifying block on each of the last 28 days through the selected date. All these calculations run when you open this view.

## Personal well-being

Rate time quality, mood and energy in Daily review. Each day has four independent entries for the entire day, morning, afternoon and evening. A dash clears a single rating. Clearing the period removes all three. Ratings and habit logs follow history retention by local calendar day. Visit counts use the busiest ten minutes with three or more visits of up to one minute to the same app. Continuous context splits count once.

Settings → Schedule can show the hour before bedtime in Daily review. A time before 06:00 ends the previous evening. With notifications enabled, you can opt into one reminder while active in the last 15 minutes. Break reminders now accumulate recorded usage only. A gap reaching the configured idle threshold restarts the count.

## Category details

Categories → Breakdown counts each visible interval once. A purpose selected in the Timeline editor wins over recognized websites and the app category. Website classification uses a local list and only domains from currently enabled browser integrations. Domain exclusions still apply. Unrecognized sites keep the app category. No browsing requests are made. Existing category reports and app rules are unchanged. A custom category such as Projects / Research creates a parent and a child. Families combine matching product editions with the same publisher prefix. Manual corrections for related products appear as suggestions during review.

Applications → New apps checks the main and user Applications directories on request. The date added is a Finder signal that can change with an update or move. It is separate from the earliest retained observation. Unknown dates stay blank. Only saving a rule adds an untracked app. Automatic scans retry unresolved apps weekly. Two anonymous checkpoints show coverage by used apps and by time across rolling 30-day windows. Clear history removes them. Labels on sessions remain in the full local backup and are removed from normal JSON exports, MCP and shared sync copies.

## Personal summary widget

The existing launcher and focus widget remains available. The additional summary widget needs a matching signing team for the app and extension. See [Apple’s App Groups documentation](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.security.application-groups). For a signed build set both the existing SIGN_IDENTITY and CHRONA_WIDGET_TEAM_ID with its ten-character team identifier. Build checks reject ad hoc signing or a mismatched team. Normal public ad hoc builds omit the extra widget.

Opt in under Personal privacy settings. The only shared fields are the timestamp and recorded and focused whole minutes including private time. The app requests refreshes about every 15 minutes. Snapshots expire after 30 minutes or at midnight. The widget cannot read the database. Revocation deletes the shared file and requests a refresh. Protection, replacement and disabling the mode revoke consent. WidgetKit controls display timing and may delay the refresh. Signed registration, refresh and removal on a real Mac remain to be tested.

## Professional timers

Use the play button in the Professional menu or start without a title in Tasks. A new task is non-billable by default. The play button on a saved entry starts a new timer with its title, project, billing flag and linked plan. Use Add time directly from Timesheet to record past work. Completed timers include idle time by default. Tasks offers a review of detected idle intervals for the last 20 affected timers in the current app session. Removing these intervals requires confirmation and may split the task. Invoiced entries are locked. Closing the app keeps the original time and drops pending review prompts.

## Professional billing

In Timesheet → Invoices, review complete unbilled entries by project in the selected period. The list shows projects needing a valid client or rate. A review opens a draft. Creating an invoice locks the included entries. Payments are manual records with up to two decimal places. Enter the amount without thousands separators using the interface language. The full-balance button fills the remainder. Removing a mistaken payment reopens that amount. A legacy paid invoice has no invented payment date. Voiding a saved invoice removes its local payment history after confirmation.

[Client statements](billing.png) list invoices and payments across all dates, grouped by original workspace, currency and client. Clear the project filter to see complete statements. Export saves a PDF locally. Chrona never submits payments or contacts clients. This covers part of the [Harvest invoicing reports](https://support.getharvest.com/hc/en-us/articles/360054457791-What-reports-and-exports-are-available-in-Harvest).

## Competition

Use [Zapier’s desktop time tracking comparison](https://zapier.com/blog/best-time-tracking-apps/) as a starting point. Recheck product documentation as each workflow is implemented. Build original Mac interactions and tests. The rows below describe work to finish or verify beyond Chrona 2.4.0. Revisit each row after implementation.

| Product | Chrona already has | Remaining desktop workflows |
| --- | --- | --- |
| [Toggl Track](https://toggl.com/track/) | Reviewed local CSV entry import, app history, browser favorites, reviewed Zapier time entry and planned task exports, one-click, repeat and foreground-app timers, opt-in browser launch and quit controls, project-linked focus, editable timers, single and batch Calendar starts, post-timer idle review, team and tag filters, Calendar actions and timer controls for Safari, Firefox, Chrome, Edge and Brave, task codes from 17 services, 13 document, three meeting and seven mail, messaging and calendar suggestions, optional Firefox and Chromium page menus and inline drafts, timer triggers for Shortcuts | Live connector and Zap history checks and additional service integrations |
| [TrackingTime](https://trackingtime.co/) | Planner, subtasks, recurrence, priorities, notes, labels, typed task fields, local file links, selected file copies, search, client and project sorting, task estimate reviews by client and project, drag scheduling, recurring calendar blocks, stacked project weeks, team capacity by day, a monthly grid beside an editable day agenda, editable work drafts and independent browser actions and optional inline task review | Live extension verification |
| [Harvest](https://www.getharvest.com/) | Fast timesheet entry, expenses, billable work, budgets, ranked hourly and fixed-fee profit estimates by client, project, first tag, task, team and person, invoices, unbilled projects, client statements, temporary on-device or reverse-proxied HTTPS client view, offline dashboard with reviewed Stripe and Square links, local and Stripe CLI event matching, partial payment ledger and QuickBooks/Xero invoice CSVs and one-time balance reads, reviewed Xero draft and US QuickBooks service invoice creation | External hosting verification, live account reconciliation checks, connected account verification and additional tax regions |
| [DoneThat](https://donethat.ai/) | Local activity, exclusions, review, pause, local questions, mood and energy check-ins, editable daily drafts, precise pauses, activity and tag suggestions, reviewed project drafts from Shortcuts, sharing review, optional local coaching, daily outcome history and post-meeting prompts | Live calendar and reminder delivery verification |
| [Rize](https://rize.io/) | Reviewed public Jira Cloud issues and v3 file intake, Linear workspace member import, issue and task creation and linking in Linear, GitHub, GitLab, ClickUp, Asana, Todoist and Notion, reviewed time entry creation in ClickUp and GitLab, device-bound public GitHub and GitLab checks, encrypted hourly connections with manual unlock, up to 500 items per manual review, single or temporary repeated reads from ClickUp, Linear, GitHub Issues, GitLab.com public issues, Asana, Notion and Todoist, reviewed task and project JSON imports, automatic local intake, app and optional domain summaries, dashboards, reviewable project suggestions, draft timesheets, file-based review, capacity, utilization, weekly and monthly staffing forecasts with daily overloads, local 30-day budget warnings, per-client billing reports, role-based signed approvals, scheduled activity CSVs and automation opportunities with editable scenarios and before/after comparisons | Live provider checks, additional issue destinations and a physical two-Mac walkthrough of signed file exchange |

## Delivery rules

- Preserve independent histories. User corrections outrank automatic labels. Never add task timers or offline reports to foreground time.
- New integrations default to off. Preview shared fields, require explicit authorization for external actions and support revocation. Keep a usable offline workflow.
- Test changes with temporary stores. Include migration, empty states, PT-BR and English, and a narrow window. Document gaps and keep working through independent features if a service or credential is unavailable.
