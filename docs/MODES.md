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

Create a project in Projects, then select it in the menu bar or assign apps under Applications. Automatic uses the assignment for the current app or an explicitly enabled workspace rule. Switching projects splits a running session. The selected date range and filters apply to the breakdown. The Clients tab groups projects by client and counts each session once. Unassigned time stays separate. Editing a rate recalculates the estimate for the entire period in the Mac’s local currency. These are estimates from app activity. Task timesheets and invoicing are planned separately.

![Professional dashboard with fictional projects](professional.png)
