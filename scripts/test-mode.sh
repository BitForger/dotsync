#!/bin/bash
# Runs a Debug build of DotSync against pretend home folders and a pretend iCloud Drive,
# so real dotfiles and real iCloud are never touched.
#
#   scripts/test-mode.sh          run as the pretend Mac "mac-a"
#   scripts/test-mode.sh mac-b    run as a second pretend Mac sharing the same pretend iCloud
#   scripts/test-mode.sh reset    delete the pretend folders and start over
#
# Quit from the menu bar (or press Ctrl-C) before switching Macs.
set -euo pipefail

root="$HOME/DotSyncTest"
mac="${1:-mac-a}"
marker="$root/.dotsync-test-root"
repo="$(cd "$(dirname "$0")/.." && pwd)"

if [ -e "$root" ] && [ ! -f "$marker" ]; then
    echo "$root exists and was not made by this script; not touching it." >&2
    exit 1
fi

if [ "$mac" = "reset" ]; then
    rm -rf "$root"
    echo "Removed $root"
    exit 0
fi

if ! [[ "$mac" =~ ^[A-Za-z0-9-]+$ ]] || [ "$mac" = "icloud" ]; then
    echo "usage: $0 [mac-a|mac-b|reset]" >&2
    exit 1
fi

mkdir -p "$root/icloud"
touch "$marker"
home="$root/$mac"
if [ ! -d "$home" ]; then
    mkdir -p "$home/.ssh"
    chmod 700 "$home/.ssh"
    for file in .zshrc .zprofile .gitconfig .vimrc .ssh/config; do
        printf '# %s from %s\n' "$file" "$mac" > "$home/$file"
    done
    chmod 600 "$home/.ssh/config"
fi

build="$repo/build/test-mode"
mkdir -p "$build"
if ! xcodebuild build -project "$repo/dotsync.xcodeproj" -scheme dotsync -configuration Debug \
    -derivedDataPath "$build" > "$build/build.log" 2>&1; then
    echo "Build failed; see $build/build.log" >&2
    exit 1
fi

echo "Running as $mac. Pretend home: $home  Pretend iCloud: $root/icloud"
DOTSYNC_TEST_ROOT="$root" DOTSYNC_TEST_MAC="$mac" \
    exec "$build/Build/Products/Debug/dotsync.app/Contents/MacOS/dotsync"
