#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mode="${1:-release}"
case "$mode" in
  release) app="dist/DiskSee.app" ;;
  universal) app="dist/universal/DiskSee.app" ;;
  debug) app=".build/preview/DiskSee.app" ;;
  *) echo "Usage: $0 [debug|release|universal]" >&2; exit 1 ;;
esac

if [[ "$mode" == universal ]]; then
    # Build one slice at a time so standalone Command Line Tools work too.
    slices=()
    for arch in arm64 x86_64; do
        swift build -c release --arch "$arch" --product DiskSee
        bin="$(swift build -c release --arch "$arch" --show-bin-path)"
        slices+=("$bin/DiskSee")
    done
    binary=".build/DiskSee-universal"
    lipo -create "${slices[@]}" -output "$binary"
else
    swift build -c "$mode" --product DiskSee
    binary="$(swift build -c "$mode" --show-bin-path)/DiskSee"
fi

icons=.build/AppIcon.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
if [[ ! -f .build/AppIcon.icns || Scripts/GenerateIcon.swift -nt .build/AppIcon.icns ]]; then
    swift Scripts/GenerateIcon.swift "$icons"
    iconutil --convert icns "$icons" -o .build/AppIcon.icns
fi

executable="$app/Contents/MacOS/DiskSee"
install -m 755 "$binary" "$executable"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp .build/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [[ "$mode" == debug ]]; then
    plutil -replace CFBundleIdentifier -string app.diskseesee.DiskSee.preview "$app/Contents/Info.plist"
else
    strip -S -x "$executable"
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --all-architectures --strict --verbose=2 "$app"
if [[ "$mode" == universal ]]; then
    lipo "$executable" -verify_arch arm64 x86_64
    lipo -info "$executable"
fi
echo "$PWD/$app"
