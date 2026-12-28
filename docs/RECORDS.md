# Records and Mac transfer

Settings → Storage → Export records or transfer to another Mac operates on one mode at a time. Pause collection and finish any running timers before preparing a final copy. Files include recorded activity, private notes, unopened capsules, optional context and work or financial data for this mode. Use a private folder.

## Move to a new Mac

1. In the source mode choose **Create copy**. Use a password of at least 12 characters. Chrona writes and verifies a new encrypted `.chronamove` file. Keep the password separately. Chrona never uploads it.
2. Transfer that file privately to the new Mac. Enable the same mode. To keep the database on an encrypted volume, set up the [database location](DESKTOP.md#local-and-encrypted-database-locations) there first.
3. Choose **Receive**, enter the password and inspect the file. Compare the mode, date and visit, app and review counts. Confirm only for a trusted transfer. Chrona builds a separate database in this mode’s current storage folder and checks it. Each database retains its own records. They are never merged.
4. Quit and reopen Chrona. Before switching it verifies the staged file again. The former database remains available for [recovery](DESKTOP.md#local-and-encrypted-database-locations). Cancelling a prepared switch leaves its files in the destination. Remove unused copies manually after checking your data.
5. Collection starts paused. Review local privacy rules, retention and integrations before resuming. Imported inventory history does not enable new scans. Starting version tracking creates a new baseline. Setup is independent for each mode.

If verification fails, leave the previous files intact and create another transfer from the source. When a disk is unavailable, reconnect it or unlock the image before retrying. An exported JSON file is a human-readable copy. The Receive command requires the encrypted transfer.

## Open JSON format v1

Choose **JSON** for an unencrypted UTF-8 document. Records come from a single database snapshot. Independent SQL counts check that all primary records were included. Chrona reads the file back and verifies its bytes and decoded counts before publishing it with a new name.

| Field | Meaning |
| --- | --- |
| version, created | Format version 1 and creation time |
| counts | Counts from apps, sessions, reviewedSessions, and journal or workEntries |
| archive.mode | personal or professional |
| archive.apps | ID, name, category and automatic status, tags, grouping, display choices, ignore and idle rules, project |
| archive.sessions | ID, app ID, start, end, reason, project, domain and optional purpose and context |
| archive.projects, goals, workdays, focusMinutes | Project definitions, goal rules, local weekdays and focus threshold |
| archive.routine, journal, experiments | Personal habits and check-ins, planning, reflections, journal entries, notes, sealed capsules and trials |
| archive.licenses, equipment | Software prices and dated changes, usefulness ratings, equipment, upgrades |
| archive.workEntries, business | Professional work ledger, clients, plans, schedules, rates, expenses, invoices, payments, staff names, availability and imported team totals |
| reviewed | IDs of reviewed app intervals |
| timeOff | Scheduled days off |
| categoryTrend, storageTrend | Category coverage and database size readings |
| inventory, recap | Optional version baseline and events, local weekly recap |
| access | Most recent retained API access entries, including client label and permissions used |

Dates use Swift Codable seconds since 2001-01-01 00:00:00 UTC. Add 978307200 for Unix seconds. Personal day keys use YYYYMMDD. Staff days off and imported review dates use YYYY-MM-DD. Weekly schedules use Sunday as 1. Durations are seconds unless marked as minutes. The session and work ledgers overlap by design. Never sum them for total foreground time. Optional fields can be absent. See the public Codable types in [ChronaCore](../Sources/ChronaCore) for nested structures.

This is the content of the selected history database. Credentials, active grants, raw client keys, machine preferences, privacy filters held in macOS defaults, storage paths, inactive stores, external vaults, separate backups and other modes are excluded. Prior device access permissions never travel with a record export.
