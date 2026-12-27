# Personal and Professional

New installations start with a choice. Existing installations continue in Personal. The original history stays at its old path and is never copied into Professional. An installation with no saved mode and ambiguous history asks for a choice before capture.

![Choosing how to track in Portuguese](modes.png)

Use Settings → General → Manage modes to enable one mode or both. Disabling preserves stored history, stops collection, closes the corresponding dashboard and revokes that mode’s MCP access. Re-enable access explicitly if needed. The disabled mode is not opened on the next launch. Theme, language, launch at login, app updates and the global pause shortcut are application-wide.

In dual mode select a mode in the menu bar, or enable separate icons. The sidebar menu opens a separate dashboard window with its own authentication. Choosing a dashboard never changes the collection rules. Pause one mode or use the global controls for both. Resume both clears both pauses and still respects scheduled hours. In Settings → Schedule, enable tracking only during selected workdays and hours. This option is off by default and supports overnight shifts.

![Menu for two active modes](dual-menu.png)

Each mode has its own SQLite database, session IDs, app exclusions, idle policy, workdays, goals, retention, integration grants, backups, vault and sync device. One macOS observer supplies foreground changes, idle duration, screen lock and sleep state. The two monitors evaluate those signals independently. Forty minutes counted by both appears in each respective history. There is no combined total across modes.

Personal retains the legacy history.sqlite and preferences. Professional lives in Professional/history.sqlite beneath the same app support directory and uses its own defaults suite. Existing personal projects remain in Settings → Data, app rules and the session editor. No client is automatically added to Professional. Automatic backups and sync use separate Keychain services. Even a shared destination and password keep the two sync file types separate. Archives without a mode are Personal. A mode marker prevents accidental mixing. This is logical isolation under one macOS account. Users with file access to the active databases can still read them.

Before testing development builds, use a synthetic preview. Run `scripts/check-modes.sh` for a local lifecycle check with temporary histories. Use `.build/debug/Chrona --preview --both` or `--preview --choose-mode` to see the interfaces.

## Professional projects

Create a project in Projects, then select it in the menu bar or assign apps under Applications. Automatic uses the assignment for the current app or an explicitly enabled workspace rule. Switching projects splits a running session. The selected date range and filters apply to the breakdown. The Clients tab groups projects by client and counts each session once. Unassigned time stays separate. Editing a rate recalculates the estimate for the entire period in the Mac’s local currency. These are estimates from app activity. Use Timesheet to calculate the value of tasks marked billable separately.

![Professional dashboard with fictional projects](professional.png)

## Professional tasks

In Tasks, enter a title and an optional project. Start begins a timer now, even while viewing a past period. The timer continues with the dashboard closed and includes idle time so it can cover work away from the Mac. Stop and save finishes it. Pausing tracking, disabling Professional, locking or sleeping the Mac, private hours, the end of a tracking shift and quitting also stop it. The timer uses the existing sampling cycle to save checkpoints. After a crash, only the last saved interval is kept. A short task can be lost before its first checkpoint. Timers never restart automatically.

Use Add time for earlier work, including time outside tracking hours. Choose the start and end with dates and seconds. Select an entry to edit or delete it. Task entries cannot overlap each other. They may overlap foreground app activity. The Tasks summary counts each second once across both sources within the selected date range. Tasks in progress enter that summary when stopped. App reports, goals, project estimates and the session timeline still use app time only.

Full Professional backups include saved task titles, projects, times and timer origin. An unencrypted backup exposes those details. Restoring a full backup replaces the ledger, including when an older backup has no tasks. Clearing Professional history also clears task entries. Retention trims them at the same cutoff as app activity. Deleting a particular app session or moving it to the Privacy Vault leaves separately entered work intact. Tasks are excluded from MCP, app exports and shared-folder sync.

## Planning and billing

1. In Projects, set the project’s client, hourly rate, optional budget and workspace. A workspace groups projects for planning and reporting inside the same Professional database. Projects must have distinct names across spaces. Moving a project moves the associated task reporting and expenses. Workspaces share permissions, a timer, retention policy and backups.
2. In Planner, set a due date, priority and estimate in minutes. Add one subtask per line. Complete the checklist and stop any running timer before completing the plan. Daily, weekly and monthly schedules create a fresh copy when you complete an occurrence. Start a timer here or link a manual entry to the plan under Tasks. Actual time includes retained, saved entries linked by ID. Deleting a plan keeps recorded hours.
3. The optional Calendar comparison reads one day after a click and macOS permission. Chrona skips canceled and all-day events, trims future time and subtracts logged intervals. Review a suggestion to open the editor. Saving is explicit. Only the chosen title, times and work fields are stored. Chrona leaves Calendar untouched.
4. Open Timesheet and choose Week or Month, or use any dashboard period. Daily totals follow local calendar boundaries. Only saved tasks count. Entries from older versions start as non-billable. Financials uses current rates and projects, rounds each project’s billable value to two decimals and subtracts recorded expenses for an estimated margin. The budget compares the selected period’s billable value with the amount set in Projects. Choose All time to compare all retained entries. Use a consistent system currency across projects and expenses.
5. For a local invoice select a workspace, including Default for projects without one, and one named client. All eligible entries must have positive rates. Widen the period to include whole entries crossing the boundary. Review the draft before creating it. Saved invoices retain project names, client, workspace, currency, rates, durations and entry references. The list spans all dates. Billed entries stay locked until their invoice is removed. You can export a PDF, mark an invoice paid or void it. Voiding removes the record and releases any remaining entries. Payment processing, tax calculations and automatic delivery are outside this workflow.
6. Export saves a PDF or CSV for the current filters. Both include project names and omit task titles unless requested. CSV uses UTC timestamps. To request a review, enter a distinctive title and save the JSON file. It contains the title, dates, daily total and billable durations, a format version and a decision. Another Professional user can open the file, review the totals and save a response. Reopen it with the same title, filters and dates to check the daily totals. This is an unsigned file exchange. Confirm the reviewer separately. A response never edits the ledger or creates an invoice.

Full backups include the plans, expenses, invoices, budgets and workspaces. Restoring an older backup replaces them with empty values. History cleanup and retention remove or trim time entries, preserving plans, expenses and frozen invoices. Remove those records separately if needed. The new planning and financial data stays out of MCP and shared-folder sync. Backups without a password and all exported documents are readable by anyone with file access.
