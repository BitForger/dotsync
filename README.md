<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/logo-dark.svg">
    <img src="branding/logo-light.svg" alt="DotSync" width="420">
  </picture>
</h1>

A lightweight macOS menu bar app that automatically syncs your config files between your Macs using iCloud Drive — no manual effort required.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/overview-dark.png">
    <img src="docs/screenshots/overview-light.png" alt="The DotSync menu open in the menu bar, next to a Settings window where every file is in sync" width="960">
  </picture>
</p>

## Overview

DotSync runs quietly in your menu bar and keeps your dotfiles and config files in sync across all your Macs. It uses iCloud Drive as the sync backend, so there's no extra account or service to set up — just iCloud, which you already have.

## Features

- **Menu bar app**: lives in your menu bar and stays out of the way
- **Automatic syncing**: at launch, after your Mac wakes, and every 5 minutes (configurable)
- **Manual sync**: **Sync Now** tells you what happened
- **Change detection by content**: modification dates are ignored
- **Conflicts are yours to decide**: if both sides changed, neither is touched until you pick one
- **Backups**: a copy is kept before DotSync replaces a file's content, and you can compare and restore them from the menu
- **Status at a glance**: the menu shows the last sync or what went wrong, and the icon changes when something needs you
- **Start at login**: optional
- **Updates itself**: checks for new versions daily, and installs one when you say so
- **Configurable file list**: add or remove files in Settings; the list is shared by your Macs

> **Secrets are uploaded too.** Every listed file is copied into your iCloud Drive as is, and backups are plain copies on your Mac. DotSync does not warn you or encrypt anything. Don't add private keys, tokens or credential files unless you accept that. Check files like `~/.zshrc` and `~/.gitconfig` for secrets as well.

## Requirements

- macOS 14 (Sonoma) or later
- iCloud Drive enabled

App Sandbox is turned off on purpose, so DotSync can read and write files such as `~/.ssh/config`.

## Installation

With [Homebrew](https://brew.sh):

```sh
brew install --cask bitforger/tap/dotsync
```

If you already copied DotSync into `/Applications` by hand, add `--adopt` so Homebrew takes over that copy.

Or install it yourself:

1. Download `DotSync-<version>.zip` from the latest release on the [Releases](../../releases) page and unzip it
2. Move `dotsync.app` to your `/Applications` folder
3. Launch the app — it will appear in your menu bar
4. *(Optional)* Open **Settings** and turn on **Start at login** under **General** to have DotSync run automatically on every login. macOS may ask you to approve it in System Settings.

If turning on **Start at login** fails with **Operation not permitted**, an entry left by an older copy of DotSync may be in the way. Open **System Settings → General → Login Items & Extensions**, select DotSync under **Open at Login**, click **−**, then turn the toggle on again.

### Updates

DotSync asks GitHub once a day whether there is a new version. If there is, you get a notification and the menu shows **Update Available**; choose it to read what changed and install. In **Settings** you can turn the check off, or have updates installed without asking the next time DotSync quits. Keep the app in `/Applications`: macOS may not let it update itself from your Downloads folder.

Version 27.1 and earlier can't update themselves. Install 27.2 or later by hand once.

## Default Files Synced

Out of the box, DotSync will sync the following files:

| File | Description |
|------|-------------|
| `~/.zshrc` | Zsh shell configuration |
| `~/.zprofile` | Zsh login profile |
| `~/.gitconfig` | Git global configuration |
| `~/.vimrc` | Vim configuration |
| `~/.ssh/config` | SSH client configuration |

You can add or remove files in **Settings**.

## How It Works

### Where things are stored

In iCloud Drive, shared by your Macs:

```
~/Library/Mobile Documents/com~apple~CloudDocs/DotSync/
├── files/                  synced copies, by path relative to your home folder
│   ├── .zshrc
│   ├── .ssh/config
│   └── _root/etc/hosts     files outside your home folder go under _root/
└── .dotsync/
    └── config.json         the file list and sync interval
```

On each Mac only:

```
~/Library/Application Support/DotSync/
├── state.json              what each file looked like at the last sync
└── backups/                earlier versions of your files
```

### First launch

If a Mac has never synced and there are no DotSync settings in iCloud Drive, DotSync asks whether this is your first Mac with it. Answer **No** if you already use it elsewhere: nothing is written, and syncing starts once the settings download. Answer **Yes** to create the default settings. You can change your answer later with **Set Up as First Mac…** in the menu.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/first-launch-dark.png">
    <img src="docs/screenshots/first-launch-light.png" alt="The question DotSync asks on first launch: Is this your first Mac with DotSync?" width="560">
  </picture>
</p>

### What a sync does

Each file's content on this Mac is compared with the copy in iCloud and with what both looked like when this Mac last synced it.

| Situation | Result |
|-----------|--------|
| Same content | Nothing to do |
| Only this Mac's copy changed | Uploaded |
| Only the iCloud copy changed | Downloaded |
| Both changed, or they differ and this Mac has never synced the file | **Conflict**: neither is touched |
| Missing or empty on one side only | The side with content is copied over |
| Missing or empty on both | Skipped |
| iCloud has not finished downloading the file | Download requested, file skipped until the next sync |

An empty file never replaces one with content.

### Resolving conflicts

A new Mac, or a Mac upgrading from an earlier version, will often start with conflicts, for example when its stock `~/.zshrc` differs from yours. The menu bar icon gets a dot in its corner and the menu lists each conflicted file. Choosing one opens a window that shows both versions side by side, with changed lines marked, and three buttons:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/conflict-dark.png">
    <img src="docs/screenshots/conflict-light.png" alt="The conflict window, comparing this Mac’s .zshrc with the iCloud version line by line" width="940">
  </picture>
</p>

- **Open Both in Editor**: opens the local file and the iCloud copy in your plain text editor, so you can merge them by hand. When you come back to the window it reads both files again.
- **Keep This Mac's Version**: replaces the iCloud copy. Your other Macs then receive it, or report a conflict if they have changes of their own.
- **Use iCloud Version**: replaces the file on this Mac.

A version that is missing or empty can't be kept. If the file changes while the window is open, the window updates and you choose again; if the two versions end up the same, **Done** closes it. The version being replaced is backed up first.

### Backups

Before a sync or a conflict choice replaces different, non-empty content, the old content is saved on the Mac doing the replacing:

```
~/Library/Application Support/DotSync/backups/<path relative to home>/<UTC time>-<n>-local|cloud
```

`local` means it was this Mac's file, `cloud` means it was the iCloud copy. The last 20 versions of each file are kept. Backups are per Mac and are not synced. They are made only when DotSync replaces content, so they are not a full history: your own edits are not saved unless a sync or a conflict choice overwrites them.

To restore one, choose **Restore a Backup…** in the menu. It works without iCloud. The window lists the files that have backups, newest first, each marked **From this Mac** or **From iCloud**; a file that is no longer in your list is marked **Not synced**. Select a backup to see it next to the file as it is now, then click **Restore This Version**. There is no confirmation: you can see what changes, and the content being replaced is backed up first, so you can undo a restore by restoring that new backup. The window stays open afterwards.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/backups-dark.png">
    <img src="docs/screenshots/backups-light.png" alt="The Backups window, comparing the current .gitconfig with an earlier version" width="960">
  </picture>
</p>

If the file or the backup changes while the window is open, nothing is restored, the window updates and you decide again. A restored file that is on your list is uploaded by the next sync. If iCloud also changed since the last sync, it shows up as a conflict instead.

### Things to know

- **Deletions don't propagate.** A file deleted (or emptied) on one Mac is copied back from the other side. To stop syncing a file, remove it from the list first. The list is shared, so this applies to all your Macs, and the copy in iCloud stays until you delete it.
- **Symlinks**: if a listed file is a symlink (a dotfiles repo, say), DotSync syncs the content of its target and writes through the link, leaving the link in place. Symlinks inside the iCloud `files/` folder are not followed.
- **Folders can't be synced**, only individual files.
- **Permissions**: files in `~/.ssh` are written with mode `0600`.
- **iCloud Drive must be on.** Without it nothing is synced and the menu says so.
- **The sync interval is shared.** Change it in **Settings** under **General**. This Mac uses the new interval right away; your other Macs pick it up at their next sync. For a value that isn't in the menu, edit `syncIntervalMinutes` in `config.json` (minimum 1).

### Upgrading from an earlier version

**Upgrade all your Macs together.** Earlier versions stored files directly in the `DotSync` folder, under their file name only. This version copies those into `files/` the first time it needs them and leaves the originals in place. A Mac still running an earlier version keeps reading and writing the old copies, so changes no longer travel between old and new versions.

A file whose name is shared by several listed files (two files called `config`, or any `config.json`) is not copied over, because the old layout can't tell them apart. After every Mac is upgraded you can delete the old copies and any `.backup` files left next to your dotfiles.

## Usage

Click the DotSync icon in the menu bar. A dot in its corner means something needs you; a dimmed icon means iCloud Drive is unavailable. The top of the menu shows when the last sync ran, or what is wrong (iCloud Drive unavailable, failed files and why, files waiting to download, conflicts).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/menu-dark.png">
    <img src="docs/screenshots/menu-light.png" alt="The DotSync menu with one conflict listed at the top and a dot on the menu bar icon" width="560">
  </picture>
</p>

| Menu Item | Description |
|-----------|-------------|
| **Conflict: *file*** | Shown for each conflicted file; opens a window to compare the versions and choose one |
| **Sync Now** | Sync immediately and report the result in a notification |
| **Settings…** | Manage files and preferences |
| **Open iCloud Folder** | Open the DotSync folder in iCloud Drive in Finder |
| **Restore a Backup…** | Browse the backups on this Mac, compare one with the current file and restore it |
| **Check for Updates…** | Look for a new version now; reads **Update Available: *version*…** when one was found |
| **Quit** | Quit the app |

Automatic syncs notify you only when a new problem appears, when files are downloaded, and when the first sync after launch succeeds.

### Settings Window

In the Settings window you can:

**Files**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-files-dark.png">
    <img src="docs/screenshots/settings-files-light.png" alt="The Files pane in Settings, with one conflict to review and the other files in sync" width="610">
  </picture>
</p>

- **See each file's status** from the last sync, and click **Review…** to settle a conflict
- **Add files**: choose **Add → Choose Files…** (hidden files are shown) or **Add → Enter Path…**, or drag files from Finder onto the list
- **Remove files**: select them and click **Remove**. They stop syncing on every Mac, existing copies are kept, and **Undo** puts them back on the list
- **Reset File List…**, in the **⋯** menu, restores the default list (asks first)

**General**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-general-dark.png">
    <img src="docs/screenshots/settings-general-light.png" alt="The General pane in Settings, with the sync interval, Start at login and update options" width="610">
  </picture>
</p>

- **Sync every**: how often to sync, on all your Macs
- **Start at login**: start DotSync automatically when you log in
- **Updates**: choose whether to check for and install new versions automatically

Changes to the file list and interval take effect right away.

## Building from Source

This project is built with **Swift** and **SwiftUI** using Xcode.

1. Clone the repository:
   ```sh
   git clone https://github.com/BitForger/dotsync.git
   ```
2. Open `dotsync.xcodeproj` in Xcode
3. Select your target Mac and press **⌘R** to build and run

Debug builds never check for updates.

## Releasing

Set `MARKETING_VERSION` in the Xcode project, merge, then push a tag such as `v27.2`. The [release workflow](.github/workflows/release.yml) signs, notarizes and publishes the app together with `appcast.xml`, the feed installed copies read. It needs these repository secrets: `DEVELOPER_ID_CERT_P12`, `DEVELOPER_ID_CERT_PASSWORD`, `APPLE_TEAM_ID`, `NOTARY_APPLE_ID`, `NOTARY_APP_PASSWORD`, `SPARKLE_PRIVATE_KEY` and `HOMEBREW_TAP_TOKEN`.

- **`SPARKLE_PRIVATE_KEY`** is the private half of `SUPublicEDKey` in `Info.plist`, made with Sparkle's `generate_keys`. Keep a backup. Don't replace it and the Developer ID certificate in the same release, or installed copies will refuse the update.
- **`HOMEBREW_TAP_TOKEN`** is a fine-grained token with Contents read and write on [homebrew-tap](https://github.com/BitForger/homebrew-tap) only. After publishing, the workflow writes the new version and checksum to the cask there. If the token is missing or expired, that job fails but the release is already out: fix the secret and re-run the failed job.
- **The feed address** in `Info.plist` is built into every installed copy, so it must keep working if the repository is ever renamed.
- **Every release must be marked as the latest** on GitHub and include `appcast.xml`, or update checks fail.

## Testing by Hand

Debug builds can run against pretend home folders and a pretend iCloud Drive, so your real dotfiles and iCloud are never touched:

```sh
scripts/test-mode.sh          # a pretend Mac called mac-a
scripts/test-mode.sh mac-b    # a second one sharing the same pretend iCloud
scripts/test-mode.sh reset    # delete ~/DotSyncTest and start over
```

Quit DotSync from its menu before switching Macs. The menu says **Test mode** so you can tell it apart from an installed copy. To walk through a conflict:

1. Run `mac-a` and answer **Yes, Set Up This Mac**. Quit.
2. Run `mac-b`. Its files differ from the copies in iCloud, so each one is listed as a conflict. Resolve one each way.
3. To see the first-launch wait, run `reset`, then `mac-b`, and answer **No, Wait for iCloud**.
4. To see iCloud Drive turned off, rename `~/DotSyncTest/icloud` while the app runs, then choose **Sync Now**.

Start at Login is disabled in test mode. Real iCloud behavior, such as downloads and syncing dot-files, can only be checked on two real Macs.

## License

This project is open source. See [LICENSE](LICENSE) for details.
