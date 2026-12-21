# Known bugs

This list came from a code review on 2026-12-20. IDs (B1 to B24) are referenced by tests in dotsyncTests/ and by docs/ROADMAP.md.

## Data loss

### B1: Cloud copy keyed by basename only

- Where: SyncManager.swift:45-46
- What happens: The cloud copy uses only the file name. ~/.ssh/config and ~/.config/foo/config share one cloud file and overwrite each other. A synced config.json also collides with the app's own config.json in the same folder.
- Fix: Key the cloud path by the path relative to $HOME. Keep the app config in a reserved location.

### B2: iCloud placeholder treated as a missing cloud file

- Where: SyncManager.swift:68-69,79
- What happens: A not-yet-downloaded file shows up as a placeholder (.name.icloud). The app reads this as "cloud missing" and uploads the stale local file over it.
- Fix: Detect placeholders and check the ubiquitous download status. Request the download and skip that file for this cycle.

### B3: Defaults overwrite an unreadable config

- Where: SyncConfig.swift:44-61
- What happens: load() writes defaults over config.json whenever it cannot read or decode the file. This covers placeholders, partial writes, collisions and future schemas. The shared file list is wiped.
- Fix: Write defaults only when the file is truly absent.

### B4: Config written non-atomically

- Where: SyncConfig.swift:65
- What happens: Another Mac can read a truncated config file. That triggers B3.
- Fix: Write with .atomic.

### B5: Newer mtime always wins on first sync

- Where: SyncManager.swift:106-120
- What happens: A fresh stock file on a new Mac has a newer mtime. It overwrites the real cloud copy. Only one .backup is kept, and the next sync overwrites that too.
- Fix: No automatic resolution for first-seen files. Track per-file sync state (last synced hash). Use timestamped backups.

### B6: Symlinked dotfiles are copied as links

- Where: SyncManager.swift:68-76,83,96,127
- What happens: The link itself is copied to iCloud, so it is dangling on other Macs. Download replaces the user's symlink with a regular file.
- Fix: Resolve links for content and write through them. Or skip links explicitly.

## Functional

### B7: Download fails when the parent directory is missing

- Where: SyncManager.swift:98,128
- What happens: Download fails when the parent directory (for example ~/.ssh) does not exist. The failure is only printed, and the app retries forever. Permissions follow the source, so ~/.ssh/config can get the wrong mode.
- Fix: Create parent directories. Enforce mode 0600 for files in ~/.ssh.

### B9: Move-then-copy leaves a window with no file

- Where: SyncManager.swift:85,98,114,128
- What happens: Remove-then-copy and move-then-copy leave a moment when the file does not exist. A crash in that moment loses the live file.
- Fix: Copy to a temp file in the same directory, then use replaceItemAt.

### B10: Sync interval setting is ignored

- Where: dotsyncApp.swift:72
- What happens: syncIntervalMinutes is saved but not used. The timer is hardcoded to 300 seconds.
- Fix: Use the config value. Re-arm the timer when it changes.

### B11: Success notifications post even when files fail

- Where: dotsyncApp.swift:82, SyncManager.swift:55-57
- What happens: "Sync completed" and "Initial sync complete" are posted even when some files failed. Errors only go to print.
- Fix: Return a SyncResult and send notifications from it, including failures.

### B12: App runs without iCloud Drive

- Where: SyncManager.swift:21-30, SyncConfig.swift:29-32
- What happens: With iCloud Drive off, the app creates a local-only folder and reports success.
- Fix: Check ubiquityIdentityToken and the CloudDocs folder first. Show a status when iCloud is unavailable.

### B13: Settings list has several problems

- Where: SettingsView.swift:22,123-138
- What happens: ForEach uses the element as its id, so duplicates break it. Add does not trim, dedupe or validate input (directories, "..", relative paths). The list is a snapshot taken when the window opens, so saving overwrites changes synced from another Mac. Reset to Defaults has no confirmation.
- Fix: Validate and dedupe entries. Merge on save. Confirm before reset.

### B15: Start-at-login toggle shows the wrong state

- Where: SettingsView.swift:78-95, LaunchAgentManager.swift:17-30
- What happens: The toggle shows on and "Installed" even when register() failed or needs approval.
- Fix: Re-read the SMAppService status. Show requiresApproval with a link to Login Items settings.

## Minor

### B14: Return key saves instead of adding

- Where: SettingsView.swift:116
- What happens: Pressing Return in the path field triggers Save instead of Add.
- Fix: Add .onSubmit to the TextField.

### B16: Backup file sits next to the live file

- Where: SyncManager.swift:111-112, 125-126
- What happens: A single .backup file sits next to the live file in ~ and in iCloud. It syncs to every Mac.
- Fix: Store backups in a dedicated folder with timestamps and retention.

### B17: Timer and Sync Now can overlap

- Where: SyncManager.swift:34
- What happens: A timer sync and a Sync Now can overlap across the notification await. This causes duplicate notifications.
- Fix: Coalesce runs with an isSyncing guard.

### B18: Timer stops while a menu is open

- Where: dotsyncApp.swift:72
- What happens: The timer does not fire while a menu is open, because it uses the default run loop mode. There is no sync on wake and no sync on iCloud change.
- Fix: Add the timer to the .common run loop modes. Add a wake observer and file watching.

### B19: Two launches can both quit

- Where: dotsyncApp.swift:31,138-148
- What happens: If two instances launch at the same time, both can quit.
- Fix: Check for an earlier instance. Activate the existing instance instead.

### B20: Config loading has side effects on every view init

- Where: SettingsView.swift:11, SyncConfig.swift:30,40
- What happens: load() and the URL getters write files and create directories. They run on every view init.
- Fix: Make the getters pure. Load the config once.

### B21: Deprecated API, wrong deployment target, and missing README notes

- Where: SettingsView.swift:80, README
- What happens: The view uses the deprecated onChange. The README says macOS 13+, but the target builds for 14.0. The README also does not say that deletions do not propagate, so a deleted file is downloaded again.
- Fix: Use the modern onChange. Set the deployment target explicitly. Update the README.

## Build and CI

### B22: Asset catalog warnings and undocumented sandbox setting

- Where: AppIcon asset catalog
- What happens: The AppIcon catalog has unassigned children and missing files, which cause build warnings. The app sandbox is off on purpose so the app can reach ~/.ssh. This is not documented.
- Fix: Assign or remove the unassigned icon children and add the missing files. Document the sandbox choice in the README.

### B23: Export options and project settings do not match

- Where: Export Options.plist
- What happens: The teamID H3YE679B58 does not match DEVELOPMENT_TEAM MPPPZ6U5V9 in the project. compileBitcode is obsolete. The header contains ___ORGANIZATIONNAME___.
- Fix: Use one team ID in both places. Remove compileBitcode. Fill in the organization name.

### B24: CI workflow does not run or build reliably

- Where: objective-c-xcode.yml
- What happens: The push trigger has empty branches, so it never fires. The workflow does not pass CODE_SIGNING_ALLOWED=NO, so signing likely fails on runners. The scheme is picked as targets[0]. There is no test step. The Xcode version is not pinned.
- Fix: Set the push branches. Add CODE_SIGNING_ALLOWED=NO. Name the scheme explicitly. Add a test step. Pin the Xcode version.

## Unverified

### B8: Two Macs may sync forever

- Where: SyncManager.swift:108,121
- What happens: Correct behavior relies on copy and iCloud preserving mtime. If either one stamps the current time, two Macs ping-pong forever.
- Fix: Compare content hashes or use sync state.

- Whether iCloud Drive reliably syncs dot-prefixed files.
- Whether secrets such as ~/.ssh/id_* or ~/.aws/credentials can be added and uploaded without a warning.
- Whether deletions propagate. They do not, so a deleted file is re-downloaded.
- Whether last-writer-wins drops the other Mac's edits when both Macs changed the same file.
