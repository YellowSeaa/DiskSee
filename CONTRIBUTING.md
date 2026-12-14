# Contributing to DiskSee

欢迎用中文或英文提交 Issue 和 Pull Request。请勿在公开截图中包含真实进程名、用户目录或其他私人信息。可用 `make preview` 生成演示界面。

## Report a problem

Describe what you did, what you saw and what you expected. Include your macOS version, Mac architecture and the relevant settings. For an alert, mention roughly how long the activity lasted. Remove personal paths, process names and other private details from screenshots or logs.

## Work on the code

Use a Mac with macOS 14 or newer and a Swift 6 toolchain. The Swift package has no external dependencies.

| Path | Purpose |
| --- | --- |
| [Sources/DiskCore](Sources/DiskCore) | Device counters, time windows, detection rules, process rankings and saved traces |
| [Sources/DiskSee/MenuBar](Sources/DiskSee/MenuBar) | AppKit status item, menu, popover and notification handling |
| [Sources/DiskSee/Monitoring](Sources/DiskSee/Monitoring) | Sampling loop, app state, preferences and incident history |
| [Sources/DiskSee/Views](Sources/DiskSee/Views) | SwiftUI panels, charts, formatting and shared styles |
| [Tests/DiskCoreTests](Tests/DiskCoreTests) | Synthetic activity patterns and a live sampling test |
| [Tests/DiskSeeTests](Tests/DiskSeeTests) | Preferences migration, incident persistence and filtered history |
| [Scripts](Scripts) and [Resources](Resources) | Packaging, icon generation, test runner and bundle properties |

1. Make a branch for one change. Include a regression test when changing how activity is measured or classified. Synthetic samples let you reproduce large bursts without writing large files.
2. Run `make test` and `make build`. The build script uses an ad hoc signature. You do not need a signing certificate to work locally.
3. For interface changes, run `make preview` in a graphical macOS session. Inspect both appearances in `.build/previews/`. Use `make screenshots` to refresh the README images if the public screenshots need to change.
4. Explain the behavior you changed and how you tested it in the pull request. Update both READMEs and the [monitoring guide](Docs/Monitoring.md) if you change the documented defaults.

GitHub Actions runs the tests on Intel Macs with macOS 15 and 26. It also runs `make universal` to build both architectures, verify the bundle signature and check that the executable contains the arm64 and x86_64 slices. Run `make test` on an Apple silicon Mac to exercise the probes there natively.

The bundled preview uses [sample data](Sources/DiskSee/Preview.swift) and a separate bundle identifier. Keep build products, signing material and live monitoring records out of commits.


## Checking resource use

Start one release build with `make run`. Wait for startup to finish, then run `make profile DURATION=60`. Compare runs on the same Mac with a similar workload, appearance and chart range. Test once with the panel closed and once with the panel pinned open. The command reports CPU time as a percentage of one core, the mean sampled physical footprint in MiB and the writes macOS attributes to the app. The measurement script stays outside the app bundle.
