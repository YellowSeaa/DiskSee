#!/bin/bash
# Run after make universal in the source directory, including older release tags.
set -euo pipefail
tools="$(cd "$(dirname "$0")" && pwd)"
source_app=dist/universal/DiskSee.app
version=$(plutil -extract CFBundleShortVersionString raw "$source_app/Contents/Info.plist")
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || "${1:-v$version}" != "v$version" ]]; then
    echo "Release tag does not match DiskSee $version" >&2
    exit 1
fi
codesign --verify --all-architectures --strict "$source_app"
stage=$(mktemp -d "$PWD/dist/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

# Keep local files, paths and unrelated build products out of the distribution.
app="$stage/image/DiskSee.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/out"
install -m 755 "$source_app/Contents/MacOS/DiskSee" "$app/Contents/MacOS/"
install -m 644 "$source_app/Contents/Info.plist" "$app/Contents/"
install -m 644 "$source_app/Contents/Resources/AppIcon.icns" "$app/Contents/Resources/"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE.txt"
codesign --force --sign - "$app"

# Fixed filenames give /releases/latest/download/ links a stable target.
base=DiskSee-macOS-universal
ditto -c -k --norsrc --keepParent "$app" "$stage/out/$base.zip"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "DiskSee $version" \
    -srcfolder "$stage/image" "$stage/out/$base.dmg"
(
    cd "$stage/out"
    shasum -a 256 "$base.dmg" "$base.zip" > SHA256SUMS
)
"$tools/verify-package.sh" "$stage/out" "v$version"
mkdir -p dist/release
mv "$stage/out/$base.dmg" "$stage/out/$base.zip" "$stage/out/SHA256SUMS" dist/release/
echo "DiskSee $version packaged in dist/release"
