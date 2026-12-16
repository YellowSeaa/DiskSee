# Contributing to DiskSee

欢迎用中文或英文提交 Issue 和 Pull Request。请勿在公开截图中包含真实进程名、用户目录或其他私人信息。可用 `make preview` 生成演示界面。

## Report a problem

Describe what you did, what you saw and what you expected. Include your macOS version, Mac architecture and the relevant settings. For an alert, mention roughly how long the activity lasted. Remove personal paths, process names and other private details from screenshots or logs.

## Work on the code

Use a Mac with macOS 14 or newer and a Swift 6 toolchain. The Swift package has no external dependencies.

| Path | Purpose |
| --- | --- |
| [Sources/DiskCore](Sources/DiskCore) | Device counters, time windows, detection rules, live rankings, process totals and saved traces |
| [Sources/DiskSee/MenuBar](Sources/DiskSee/MenuBar) | AppKit status item, menu, popover and notification handling |
| [Sources/DiskSee/Monitoring](Sources/DiskSee/Monitoring) | Sampling loop, app state, chart ranges, local history and incident tracking |
| [Sources/DiskSee/Views](Sources/DiskSee/Views) | SwiftUI panels, charts, formatting and shared styles |
| [Tests/DiskCoreTests](Tests/DiskCoreTests) | Synthetic activity patterns and a live sampling test |
| [Tests/DiskSeeTests](Tests/DiskSeeTests) | Preferences migration, archive recovery, process filters and incident history |
| [Scripts](Scripts) and [Resources](Resources) | Packaging, icon generation, test runner and bundle properties |

1. Make a branch for one change. Include a regression test when changing how activity is measured or classified. Synthetic samples let you reproduce large bursts without writing large files.
2. Run `make test` and `make build`. The build script uses an ad hoc signature. You do not need a signing certificate to work locally.
3. For interface changes, run `make preview` in a graphical macOS session. Inspect both appearances in `.build/previews/`. Use `make screenshots` to refresh the README images if the public screenshots need to change.
4. Explain the behavior you changed and how you tested it in the pull request. Update both READMEs and the [monitoring guide](Docs/Monitoring.md) if you change the documented defaults.

GitHub Actions runs the tests on Intel Macs with macOS 15 and 26. It also runs `make package` to build and compare the two downloads. Run `make test` on an Apple silicon Mac to exercise the probes there natively.

The bundled preview uses [sample data](Sources/DiskSee/Preview.swift) and a separate bundle identifier. Keep build products, signing material and live monitoring records out of commits.

## Releases

For a local check, run `make package`. The DMG and ZIP in `dist/release/` each contain the same universal, ad hoc signed app with its MIT license. The packaging scripts verify the version, both architectures, the signatures and the SHA-256 checksums. The app has no Developer ID signature or Apple notarization. Keep the first-launch guidance in both READMEs and the release notes.

For a stable release, use a Mac with Python 3 and an authenticated GitHub CLI that can write to this project and [the Homebrew tap](https://github.com/YellowSeaa/homebrew-tap).

1. Increment both version fields in `Resources/Info.plist`, commit and push. Wait for the macOS checks.
2. From that commit, create and push an annotated tag matching the short version.
3. Run `make publish` to test an isolated export of the tag, create a release with its downloads attached, then update Homebrew. Use `make publish NOTES=/path/to/notes.md` for custom notes.

```sh
tag="v$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
git tag -a "$tag" -m "DiskSee $tag"
git push origin "refs/tags/$tag"
make publish
```

When publishing directly on GitHub, [Mac downloads](.github/workflows/release.yml) builds missing downloads from the published tag or verifies a complete set. It stops on a partial upload and never replaces existing files. After the workflow succeeds, run `make sync-tap` locally to update the tap using your GitHub CLI login. You can also use this command to retry the tap step alone. The workflow has no credentials for the tap.

The tap update reads the latest stable release, verifies the downloads against GitHub's digests and `SHA256SUMS`, and pins the ZIP checksum. It refuses downgrades or a changed checksum for the same version. Use a new version to publish a changed binary. Test this logic with `python3 -B -m unittest discover -s Tests/Distribution`.

## Checking resource use

Start one release build with `make run`. Wait for startup to finish, then run `make profile DURATION=60`. Compare runs on the same Mac with a similar workload, appearance and chart range. Test once with the panel closed and once with the panel pinned open. The command reports CPU time as a percentage of one core, the mean sampled physical footprint in MiB and the writes macOS attributes to the app. The measurement script stays outside the app bundle.
