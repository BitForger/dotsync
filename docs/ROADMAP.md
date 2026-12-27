# DotSync roadmap

Written 2026-12-20, after a full code review. Bug IDs (B1…) refer to [BUGS.md](BUGS.md).

DotSync's promise is simple: your dotfiles match on every Mac and you never think about it. A sync tool that can lose a `.zshrc` breaks that promise, so the order below is safety first, then a sync engine that knows what actually changed, then visibility, then new features.

## Guiding decisions

- **Never lose a byte.** Any write that replaces content keeps a recoverable copy first. When in doubt, keep both versions and ask the user.
- **Decide by content, not clocks.** Modification times differ between machines and iCloud can rewrite them. Hashes and a record of the last synced state are what tell us who changed what.
- **Stay small.** DotSync is for people who want sync without running a git repo. It should not become chezmoi.
- **Plain iCloud Drive folder for now.** Files stay inspectable in Finder, and no CloudKit schema or sandbox entitlements are needed. Revisit this only if placeholder handling (B2) can't be made reliable.

## Milestone 0.2: Stop losing data

Goal: safe to leave running on real dotfiles. No new features.

| Work | Fixes |
|---|---|
| Store cloud copies by path relative to `$HOME` (`DotSync/files/.ssh/config`), with a one-time migration from the flat layout | B1 |
| Move the app config to a reserved path (`DotSync/.dotsync/config.json`), write it atomically, and only write defaults when the file is truly absent | B1, B3, B4, B20 |
| Detect iCloud placeholders and files still downloading: request the download, skip the file this cycle | B2 |
| Replace files atomically (write to a temp file, then `replaceItemAt`), creating parent folders and keeping `0600` under `~/.ssh` | B7, B9 |
| Handle symlinks: sync the target's content and write through the link. Never replace a link with a regular file | B6 |
| Timestamped backups on each Mac in `~/Library/Application Support/DotSync/backups/`, keeping the last 20 per file, not next to the live file | B5, B16 |
| Refuse to start when iCloud Drive is off, and say so in the menu | B12 |
| CI: build and test on every push, signing off, scheme pinned; fix the team ID mismatch | B23, B24 |

The known-issue tests for these now pass as normal tests (`RegressionTests.swift`). Current status per bug is in [BUGS.md](BUGS.md).

## Milestone 0.3: A sync engine that knows what changed

Goal: no more last-writer-wins guesses.

- **Sync state.** Each Mac records, per file, the content hash it last synced (`DotSync/.dotsync/state/<host>.json`). A sync then compares local, cloud and last-synced:
  - only local changed → upload
  - only cloud changed → download
  - both changed → conflict: keep both, notify, don't overwrite
  - neither changed → nothing to do
- **First run on a new Mac** counts as a conflict when the contents differ, which fixes the fresh-`.zshrc`-wins case (B5). Offer "use iCloud version for all" once.
- **Deletions** propagate as tombstones, opt-in per file, with the deleted content kept in backups (B21).
- **Event-driven sync.** Watch local files with FSEvents and the iCloud folder with `NSMetadataQuery`, sync on wake, and keep the timer as a fallback at the configured interval (B10, B18). Coalesce overlapping runs (B17).
- **A `SyncResult` value** listing uploads, downloads, conflicts and failures drives notifications. Notify on failures and conflicts, stay quiet otherwise (B11).

## Milestone 0.4: See and fix what's happening

Goal: the user can tell at a glance whether things are fine, and fix them when they aren't.

- **Status in the menu** ([screenshot](screenshots/menu-light.png)): last sync time, a warning badge on conflicts or errors, and per-file state on hover.
- **Conflict resolver** ([screenshot](screenshots/conflict-light.png)): a side-by-side diff with "keep mine", "keep iCloud's" and "open both in editor".
- **Backup history** ([screenshot](screenshots/backups-light.png)): browse and restore past versions of any file.
- **Better settings** ([screenshot](screenshots/settings-files-light.png)): a file picker that shows hidden files, validation and dedupe of paths, Return adds a path, confirm before reset (B13, B14). A login-item toggle that reflects the real `SMAppService` status and links to System Settings when approval is needed (B15). A "Pause syncing" switch.
- Settles the deployment target and README requirements, and cleans up deprecations and the asset catalog (B21, B22).

## Milestone 0.5: More than single files

- **Folders**, e.g. `~/.config/nvim`, with ignore patterns (`.DS_Store`, caches, `*.log`).
- **Per-Mac differences**: a file can be marked "this Mac only", and DotSync documents the `source ~/.zshrc.local` pattern for host-specific settings.
- **Secrets guard**: warn before adding private keys, tokens or credentials files (`id_*`, `.aws/credentials`, `.netrc`). Optionally encrypt them with a key kept in iCloud Keychain.
- **Presets**: one-click lists for common tools (Git, zsh, Vim/Neovim, SSH, tmux, Starship, Ghostty).

## Milestone 1.0: Ready for other people

- Notarized Developer ID builds from CI with Sparkle updates (done in 27.2), and a Homebrew cask.
- An onboarding window: check iCloud, pick files, and pick a source of truth on the first Mac.
- A small CLI (`dotsync status`, `dotsync sync`, `dotsync restore <file>`) that talks to the running app.
- README rewritten around safety: what is backed up and where, and how conflicts work.

## Later, maybe

- Export to and import from a git repo, for people who outgrow DotSync.
- Sync app preferences (`defaults export` domains), which is risky and needs its own design.
- Linux or Windows support: not planned while the backend is iCloud Drive.

## Open questions

1. Does iCloud Drive reliably sync dot-prefixed files and keep modification times? Test this on two Macs before 0.2 ships. If it doesn't, store cloud copies under visible names.
2. Is it acceptable to require the user to resolve conflicts, or should one Mac be designated the primary?
3. Backups are currently kept on each Mac only. Should they also go to iCloud, where they would use storage but survive a lost Mac?
