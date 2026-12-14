#!/bin/bash
# Check a local build or a fresh download before publishing its Homebrew checksum.
set -euo pipefail
cd "${1:?Expected the directory containing both archives and SHA256SUMS}"
tag=${2:?Expected a release tag such as v1.2.0}
base=DiskSee-macOS-universal
shasum -a 256 "$base.dmg" "$base.zip" | diff -u SHA256SUMS -
work=$(mktemp -d)
mounted=false
cleanup() {
    if [[ "$mounted" = true ]]; then
        hdiutil detach -quiet "$work/dmg" || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT

ditto -x -k "$base.zip" "$work/zip"
app="$work/zip/DiskSee.app"
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = app.diskseesee.DiskSee
test "v$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$tag"
test "$(plutil -extract LSMinimumSystemVersion raw "$plist")" = 14.0
test -s "$app/Contents/Resources/AppIcon.icns"
test -s "$app/Contents/Resources/LICENSE.txt"
test -x "$app/Contents/MacOS/DiskSee"
lipo "$app/Contents/MacOS/DiskSee" -verify_arch arm64 x86_64
codesign --verify --all-architectures --strict --verbose=2 "$app"
hdiutil verify -quiet "$base.dmg"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/dmg" "$base.dmg"
mounted=true
test "$(readlink "$work/dmg/Applications")" = /Applications
diff -qr "$app" "$work/dmg/DiskSee.app"
codesign --verify --all-architectures --strict "$work/dmg/DiskSee.app"
echo "Verified $tag SHA-256, bundle version, architectures and identical DMG/ZIP apps."
