# Protecting your data

Everything on Settings → Storage is optional. Choose a strong, unique password of at least 12 characters. There is no recovery service. Encrypted files use the same versioned PBKDF2 and AES-GCM container as manual backups.

## Select the mode first

Open Storage from the dashboard whose history you want to manage. Each mode has its own backup and sync setup. Check the mode before choosing the destination or using Restore. Backups and vaults from versions before 2.2 belong to Personal. Restoring or unsealing a file from another mode is rejected. Disabling a mode stops automatic jobs while retaining local settings and files. To remove a stored password, turn off the corresponding storage job in that mode.

## Privacy Vault

Choose all apps or a single app. Move sessions completed before a selected local date to a new .chronavault file in a folder you control. The active session stays in place. Chrona rereads and authenticates the encrypted file and checks the original rows inside a transaction before removing them. A conflict preserves the original history. A verified file may remain after an interrupted move.

Inspect an archive in Storage. Restore adds missing sessions, leaves matching rows alone and cancels the transaction on conflicting edits or overlap. Returning sessions to ordinary history makes them available to enabled integrations again. The encrypted file remains yours. Back it up separately and keep the password safe. It is never stored by Chrona.

This protects archived intervals. The live SQLite database, app registry, projects, prior copies, external sync snapshots and file system snapshots can still contain information. Secure deletion from SSDs or existing snapshots is not guaranteed. For whole-volume protection use FileVault. Clearing active history and retention rules leave external files intact.

## Daily backups

Choose a destination and authorize Keychain storage on this Mac. Each successful run writes a new verified .chrona file containing the active history and its settings. Full backups include local session context, Personal experiments and licenses. They omit consent, local folder paths and dashboard layouts. Restore with Settings → Data. Keep enough free space and manage old files yourself. Previously sealed files are independent. Automatic jobs run while Chrona tracks and resume after a pause or unlock. Errors are visible under Storage.

## Optional shared folder

Choose the same folder on each Mac, for example a dedicated iCloud Drive folder, and the same password. Folder sharing and transport are managed by your provider. Keep files available locally. Each device only replaces its own encrypted snapshot (.chronasync for Personal or .chronaworksync for Professional), on setup, every 30 minutes and on demand. Snapshots cover the last 30 days of times, application names and identifiers. They omit projects, URLs, domains, rates, goals and custom app settings. Device identifiers, file sizes and modification dates are visible to the folder provider.

Within each mode, Storage shows combined time, per-device totals, simultaneous time removed and the combined app ranking. The viewing Mac has priority during concurrent usage, followed by device ID order. Rankings may therefore differ across Macs. Snapshots from other Macs are read-only. They never merge into local history, backups, exports or MCP responses. A local edit or deletion is reflected after the next successful sync. Offline devices can show old data until then. Unreadable snapshots are counted and skipped.

Disable each job to revoke scheduling and remove its local Keychain item. Existing copies remain. Remove the corresponding files from your provider and its trash or version history separately if necessary. To rotate a shared password, disable all Macs and choose a fresh folder and password on all devices.
