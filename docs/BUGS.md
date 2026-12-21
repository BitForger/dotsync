# Known bugs

This list came from a code review on 2026-12-20. IDs (B1 to B24) are referenced by tests in dotsyncTests/ and by docs/ROADMAP.md. "Where" and "What happens" describe the code as reviewed; "Status" describes it now.

## Data loss

### B1: Cloud copy keyed by basename only

- Where: SyncManager.swift:45-46
- What happens: The cloud copy uses only the file name. ~/.ssh/config and ~/.config/foo/config share one cloud file and overwrite each other. A synced config.json also collides with the app's own config.json in the same folder.
- Fix: Key the cloud path by the path relative to $HOME. Keep the app config in a reserved location.
- Status: Fixed. Copies live under `files/<path relative to $HOME>` (`files/_root/...` outside home) and the app config in `.dotsync/`. Old flat copies are copied over, not removed.

### B2: iCloud placeholder treated as a missing cloud file

- Where: SyncManager.swift:68-69,79
- What happens: A not-yet-downloaded file shows up as a placeholder (.name.icloud). The app reads this as "cloud missing" and uploads the stale local file over it.
- Fix: Detect placeholders and check the ubiquitous download status. Request the download and skip that file for this cycle.
- Status: Fixed in code: `.icloud` placeholders and items whose download status is not current are requested and skipped. Tested with fake placeholders only, not against real iCloud.

### B3: Defaults overwrite an unreadable config

- Where: SyncConfig.swift:44-61
- What happens: load() writes defaults over config.json whenever it cannot read or decode the file. This covers placeholders, partial writes, collisions and future schemas. The shared file list is wiped.
- Fix: Write defaults only when the file is truly absent.
- Status: Fixed. Defaults are written only when no config file, placeholder or old flat config exists. Untested: a new Mac where iCloud has not yet listed the DotSync folder at all would look the same as a first run.

### B4: Config written non-atomically

- Where: SyncConfig.swift:65
- What happens: Another Mac can read a truncated config file. That triggers B3.
- Fix: Write with .atomic.
- Status: Fixed. Written to a temp file and renamed into place.

### B5: Newer mtime always wins on first sync

- Where: SyncManager.swift:106-120
- What happens: A fresh stock file on a new Mac has a newer mtime. It overwrites the real cloud copy. Only one .backup is kept, and the next sync overwrites that too.
- Fix: No automatic resolution for first-seen files. Track per-file sync state (last synced hash). Use timestamped backups.
- Status: Fixed. Differing files with no recorded state are conflicts, resolved from the menu; backups are timestamped, last 20 per file.

### B6: Symlinked dotfiles are copied as links

- Where: SyncManager.swift:68-76,83,96,127
- What happens: The link itself is copied to iCloud, so it is dangling on other Macs. Download replaces the user's symlink with a regular file.
- Fix: Resolve links for content and write through them. Or skip links explicitly.
- Status: Fixed. A local link's target is read and written through; symlinks in the cloud folder are refused.

### B25: A new Mac could set itself up before iCloud delivered the settings

- Where: SyncConfig.swift (read), SyncManager.swift (syncAllFiles)
- What happens: With no settings visible yet, a new Mac wrote the default settings and uploaded its own files.
- Fix: A Mac that has never synced writes nothing until the settings arrive or the user says it is the first Mac.
- Status: Fixed in code, untested on real iCloud. One narrower case remains: if the settings arrive before the synced files do, a file can be uploaded while its iCloud copy is still on the way.

## Functional

### B7: Download fails when the parent directory is missing

- Where: SyncManager.swift:98,128
- What happens: Download fails when the parent directory (for example ~/.ssh) does not exist. The failure is only printed, and the app retries forever. Permissions follow the source, so ~/.ssh/config can get the wrong mode.
- Fix: Create parent directories. Enforce mode 0600 for files in ~/.ssh.
- Status: Fixed. Parent folders are created (`~/.ssh` as 0700) and files under `~/.ssh` get 0600.

### B9: Move-then-copy leaves a window with no file

- Where: SyncManager.swift:85,98,114,128
- What happens: Remove-then-copy and move-then-copy leave a moment when the file does not exist. A crash in that moment loses the live file.
- Fix: Copy to a temp file in the same directory, then use replaceItemAt.
- Status: Fixed. Temp file in the same directory, then `rename`.

### B10: Sync interval setting is ignored

- Where: dotsyncApp.swift:72
- What happens: syncIntervalMinutes is saved but not used. The timer is hardcoded to 300 seconds.
- Fix: Use the config value. Re-arm the timer when it changes.
- Status: Fixed. The timer uses `syncIntervalMinutes` (at least 1) and is re-armed after a sync that reads a different value. So a change takes effect after the next sync.

### B11: Success notifications post even when files fail

- Where: dotsyncApp.swift:82, SyncManager.swift:55-57
- What happens: "Sync completed" and "Initial sync complete" are posted even when some files failed. Errors only go to print.
- Fix: Return a SyncResult and send notifications from it, including failures.
- Status: Fixed. Notifications come only from the engine, one per run at most; Sync Now reports the actual result and says "completed" only if every file was handled. Not checked in the running app.

### B12: App runs without iCloud Drive

- Where: SyncManager.swift:21-30, SyncConfig.swift:29-32
- What happens: With iCloud Drive off, the app creates a local-only folder and reports success.
- Fix: Check ubiquityIdentityToken and the CloudDocs folder first. Show a status when iCloud is unavailable.
- Status: Fixed. Nothing syncs or is created when the CloudDocs folder is missing, and the menu says so. `ubiquityIdentityToken` is not checked. Not tried with iCloud Drive really turned off.

### B13: Settings list has several problems

- Where: SettingsView.swift:22,123-138
- What happens: ForEach uses the element as its id, so duplicates break it. Add does not trim, dedupe or validate input (directories, "..", relative paths). The list is a snapshot taken when the window opens, so saving overwrites changes synced from another Mac. Reset to Defaults has no confirmation.
- Fix: Validate and dedupe entries. Merge on save. Confirm before reset.
- Status: Fixed. Input is trimmed, validated and deduplicated, edits are applied to a freshly loaded list, rows are identified by position, and reset asks first.

### B15: Start-at-login toggle shows the wrong state

- Where: SettingsView.swift:78-95, LaunchAgentManager.swift:17-30
- What happens: The toggle shows on and "Installed" even when register() failed or needs approval.
- Fix: Re-read the SMAppService status. Show requiresApproval with a link to Login Items settings.
- Status: Fixed. The toggle shows the real `SMAppService` status, with a link to Login Items when approval is needed. Tested with a fake service only.

## Minor

### B14: Return key saves instead of adding

- Where: SettingsView.swift:116
- What happens: Pressing Return in the path field triggers Save instead of Add.
- Fix: Add .onSubmit to the TextField.
- Status: Fixed. Return adds the path.

### B16: Backup file sits next to the live file

- Where: SyncManager.swift:111-112, 125-126
- What happens: A single .backup file sits next to the live file in ~ and in iCloud. It syncs to every Mac.
- Fix: Store backups in a dedicated folder with timestamps and retention.
- Status: Fixed. Backups are in `~/Library/Application Support/DotSync/backups`, on this Mac only. `.backup` files made by earlier versions are not cleaned up.

### B17: Timer and Sync Now can overlap

- Where: SyncManager.swift:34
- What happens: A timer sync and a Sync Now can overlap across the notification await. This causes duplicate notifications.
- Fix: Coalesce runs with an isSyncing guard.
- Status: Fixed. Calls made while a sync is running share its result. A sync after resolving a conflict starts a new run.

### B18: Timer stops while a menu is open

- Where: dotsyncApp.swift:72
- What happens: The timer does not fire while a menu is open, because it uses the default run loop mode. There is no sync on wake and no sync on iCloud change.
- Fix: Add the timer to the .common run loop modes. Add a wake observer and file watching.
- Status: Partly fixed. The timer runs in `.common` modes and the app syncs on wake. There is still no file or iCloud change watching. The timer and wake behavior are not covered by tests.

### B19: Two launches can both quit

- Where: dotsyncApp.swift:31,138-148
- What happens: If two instances launch at the same time, both can quit.
- Fix: Check for an earlier instance. Activate the existing instance instead.
- Status: Fixed. Only an instance that finds an older one exits (launch date, then process ID). The rule is tested; two real simultaneous launches were not tried.

### B20: Config loading has side effects on every view init

- Where: SettingsView.swift:11, SyncConfig.swift:30,40
- What happens: load() and the URL getters write files and create directories. They run on every view init.
- Fix: Make the getters pure. Load the config once.
- Status: Fixed. The URL getters are pure and no directories are created. `load()` still writes `config.json` when it is absent or needs migrating, if its folder already exists. Settings loads on appear instead of on init.

### B21: Deprecated API, wrong deployment target, and missing README notes

- Where: SettingsView.swift:80, README
- What happens: The view uses the deprecated onChange. The README says macOS 13+, but the target builds for 14.0. The README also does not say that deletions do not propagate, so a deleted file is downloaded again.
- Fix: Use the modern onChange. Set the deployment target explicitly. Update the README.
- Status: Fixed. New `onChange`, deployment target 14.0, and the README covers requirements and deletions.

## Build and CI

### B22: Asset catalog warnings and undocumented sandbox setting

- Where: AppIcon asset catalog
- What happens: The AppIcon catalog has unassigned children and missing files, which cause build warnings. The app sandbox is off on purpose so the app can reach ~/.ssh. This is not documented.
- Fix: Assign or remove the unassigned icon children and add the missing files. Document the sandbox choice in the README.
- Status: Fixed. A clean build shows no asset catalog warnings and the README says the sandbox is off on purpose.

### B23: Export options and project settings do not match

- Where: Export Options.plist
- What happens: The teamID H3YE679B58 does not match DEVELOPMENT_TEAM MPPPZ6U5V9 in the project. compileBitcode is obsolete. The header contains ___ORGANIZATIONNAME___.
- Fix: Use one team ID in both places. Remove compileBitcode. Fill in the organization name.
- Status: Fixed. Export Options.plist now uses MPPPZ6U5V9, the same team as the project. Signing a release still needs a Developer ID Application certificate for that team, which was not on the Mac used for this work.

### B24: CI workflow does not run or build reliably

- Where: objective-c-xcode.yml
- What happens: The push trigger has empty branches, so it never fires. The workflow does not pass CODE_SIGNING_ALLOWED=NO, so signing likely fails on runners. The scheme is picked as targets[0]. There is no test step. The Xcode version is not pinned.
- Fix: Set the push branches. Add CODE_SIGNING_ALLOWED=NO. Name the scheme explicitly. Add a test step. Pin the Xcode version.
- Status: Fixed. The build and test job passed on pull request 3. The workflow now has push branches, signing off, a named scheme, a test step and a pinned Xcode (26.6 on `macos-26`; local development uses 27.3).

## Unverified

### B8: Two Macs may sync forever

- Where: SyncManager.swift:108,121
- What happens: Correct behavior relies on copy and iCloud preserving mtime. If either one stamps the current time, two Macs ping-pong forever.
- Fix: Compare content hashes or use sync state.
- Status: Fixed in code: decisions use content hashes and recorded state, not mtimes. Untested on two Macs.

- Whether iCloud Drive reliably syncs dot-prefixed files. Still untested on two Macs, as is everything else that depends on real iCloud behavior.
- Whether secrets such as ~/.ssh/id_* or ~/.aws/credentials can be added and uploaded without a warning. They can; the README warns about it.
- Whether deletions propagate. They do not, so a deleted file is re-downloaded. Still true, and documented in the README.
- Whether last-writer-wins drops the other Mac's edits when both Macs changed the same file. It no longer does: that is a conflict.
