#!/bin/bash
# Install a checked Panto release. Leave verification and recording data intact.
set -euo pipefail
version=0.7.0
digest=fbc0bb0fbfb2138231f98a47b2649cf5b3dff9de653604e4dfa48b1017dbe299
url="https://github.com/AbayAtazhan/panto/releases/download/v$version/Panto.dmg"
dest=/Applications/Panto.app
if pgrep -x Panto >/dev/null; then echo "Quit Panto before installing an update."; exit 1; fi
tmp=$(mktemp -d)
stage=""
backup=""
cleanup() {
    hdiutil detach "$tmp/mount" -quiet 2>/dev/null || true
    if [ -n "$backup" ] && [ -d "$backup" ] && [ ! -e "$dest" ]; then
        mv "$backup" "$dest" || echo "Previous copy is at $backup"
    fi
    if [ -n "$stage" ]; then rmdir "$stage" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
curl --proto '=https' --proto-redir '=https' --fail --location --show-error --progress-bar "$url" -o "$tmp/Panto.dmg"
printf '%s  %s\n' "$digest" "$tmp/Panto.dmg" | shasum -a 256 -c -
mkdir "$tmp/mount"
hdiutil attach "$tmp/Panto.dmg" -readonly -nobrowse -mountpoint "$tmp/mount" -quiet
stage=$(mktemp -d /Applications/.panto-stage.XXXXXX)
ditto "$tmp/mount/Panto.app" "$stage/Panto.app"
codesign --verify --strict --deep "$stage/Panto.app"
plist="$stage/Panto.app/Contents/Info.plist"
[ "$(plutil -extract CFBundleIdentifier raw "$plist")" = "app.panto.recorder" ]
[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version" ]
if [ -L "$dest" ]; then echo "Refusing to replace a symbolic link."; exit 1; fi
if [ -e "$dest" ]; then
    [ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" = "app.panto.recorder" ]
    backup="$stage/previous.app"
    mv "$dest" "$backup"
fi
mv "$stage/Panto.app" "$dest"
if ! open "$dest"; then
    mv "$dest" "$stage/Panto.app"
    echo "macOS could not open Panto. The installer will restore any previous copy."
    exit 1
fi
if [ -n "$backup" ]; then
    echo "Previous copy kept at $backup"
fi
echo "Panto $version installed. Recordings and privacy settings were preserved."
