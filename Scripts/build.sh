#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${1:-release}"
case "$configuration" in
  release) app="dist/DiskSee.app" ;;
  debug) app=".build/preview/DiskSee.app" ;;
  *) echo "Usage: $0 [debug|release]" >&2; exit 1 ;;
esac
swift build -c "$configuration" --product DiskSee
bin="$(swift build -c "$configuration" --show-bin-path)"
icons=.build/AppIcon.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
if [[ ! -f .build/AppIcon.icns || Scripts/GenerateIcon.swift -nt .build/AppIcon.icns ]]; then
    swift Scripts/GenerateIcon.swift "$icons"
    iconutil --convert icns "$icons" -o .build/AppIcon.icns
fi
install -m 755 "$bin/DiskSee" "$app/Contents/MacOS/DiskSee"
if [[ "$configuration" == release ]]; then
    strip -S -x "$app/Contents/MacOS/DiskSee"
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
cp .build/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
plutil -lint "$app/Contents/Info.plist"
if [[ "$configuration" == debug ]]; then
    plutil -replace CFBundleIdentifier -string app.diskseesee.DiskSee.preview "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
echo "$PWD/$app"
