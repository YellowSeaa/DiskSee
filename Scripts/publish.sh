#!/bin/bash
# Publish a pushed, annotated tag with all assets present at the time it goes live.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=YellowSeaa/DiskSee
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
tag="v$version"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
commit=$(git rev-parse "refs/tags/$tag^{commit}")
remote=$(git ls-remote "https://github.com/$repo.git" "refs/tags/$tag^{}" | cut -f1)
if [[ "$remote" != "$commit" || "$commit" != "$(git rev-parse HEAD)" ]]; then
    echo "Check out the commit for the pushed, annotated tag $tag." >&2
    exit 1
fi
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
    echo "$tag already exists. Use make sync-tap to retry only the Homebrew update." >&2
    exit 1
fi

# Use an isolated export, never the working tree or an existing local app.
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git archive "$commit" | tar -xf - -C "$work"
(
    cd "$work"
    make test universal
    "$root/Scripts/package.sh" "$tag"
)
assets="$work/dist/release"
notes=(--generate-notes --notes "Install with \`brew install --cask yellowseaa/tap/disksee\` or use the universal DMG below. The app is ad hoc signed and has not been notarized by Apple. [安装说明 · Installation](https://github.com/$repo#快速开始)")
if [[ -n "${NOTES:-}" ]]; then
    notes=(--notes-file "$NOTES")
fi
gh release create "$tag" --repo "$repo" --verify-tag --title "DiskSee $version" \
    "${notes[@]}" "$assets/DiskSee-macOS-universal.dmg" "$assets/DiskSee-macOS-universal.zip" "$assets/SHA256SUMS"
