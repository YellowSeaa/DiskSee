<p align="center">
  <img src="Docs/Images/AppIcon.png" width="96" alt="DiskSee icon">
</p>

<h1 align="center">DiskSee</h1>

<p align="center">Watch disk I/O in the Mac menu bar and see which processes read or wrote the most over the last 24 hours.</p>

<p align="center">
  <a href="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml"><img src="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml/badge.svg?branch=main" alt="macOS tests and app build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-297660" alt="MIT License"></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> · English · <a href="https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.dmg">Download for Mac</a> · <a href="#quick-start">Installation</a> · <a href="#alerts">Alerts</a>
</p>

<p align="center">
  <img src="Docs/Images/Overview.png" width="45%" alt="Read and write rates, activity chart, top processes and memory pressure">
  <img src="Docs/Images/History.png" width="45%" alt="Saved activity leading up to a sustained write alert">
</p>

<p align="center"><sub>Overview and incident history with sample data. <a href="Docs/Images/Overview-Dark.png">View the dark appearance</a> or the <a href="Docs/Images/Growth.png">growth ranking and incident markers</a>.</sub></p>

DiskSee is a native macOS menu bar app built with Swift, SwiftUI and AppKit. It checks reads, writes, operation counts and swap activity independently. A runaway log writer can trigger a warning even when memory pressure is normal.

## Quick start

DiskSee runs on **macOS 14 or later** on Apple silicon and Intel Macs. The interface is in Simplified Chinese. Choose one installation method. Neither requires Xcode.

**Direct download**　[Download the DMG](https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.dmg), open it and drag DiskSee to Applications. A [ZIP archive](https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.zip) is also available. The [release page](https://github.com/YellowSeaa/DiskSee/releases/latest) lists SHA-256 checksums for both downloads.

**Homebrew**　Install from the [project's third-party tap](https://github.com/YellowSeaa/homebrew-tap).

```sh
brew install --cask yellowseaa/tap/disksee
```

**First launch**　Open DiskSee in Applications. Both methods install the same ad hoc signed app. It has not been notarized by Apple. If macOS cannot verify the developer, check the source first. If you trust this copy, follow [Apple's instructions](https://support.apple.com/102445) to select **Open Anyway** for DiskSee in System Settings → Privacy & Security. You can also [build from source](#development).

Look for a drive in the menu bar. The default layout shows **读** (read) above **写** (write). K, M and G mean KB/s, MB/s and GB/s. DiskSee has no Dock icon. Notifications and launch at login are both off by default.

**Updates and removal**　Right-click the menu bar item and quit DiskSee first. For manual installs, replace the old app with the new one. Move any manually installed copy aside before switching to Homebrew. A normal uninstall keeps preferences, incidents and saved activity.

| Homebrew action | Command |
| --- | --- |
| Update | `brew update && brew upgrade --cask yellowseaa/tap/disksee` |
| Uninstall | `brew uninstall --cask yellowseaa/tap/disksee` |

## Menu bar styles

Open the gear menu and select **菜单栏样式** to preview and apply changes. You can also right-click the menu bar item to switch layouts. Pick a drive, platter or disk stack. Choose Chinese labels or R/W, with optional blue read and orange write accents.

| Layout | Display |
| --- | --- |
| 双行读写 / 横排读写 | Read and write speeds in two rows or one larger line |
| 只看读取 / 只看写入 / 读写合计 | Reads, writes or combined throughput |
| 活动图 | The last 30 seconds of activity, reads above writes. Both rows share a scale with two seconds per column. |
| 磁盘占用 / 仅图标 | Space used on the disk containing macOS or just the icon. Hover for live read and write speeds. |

An orange dot on the disk indicates an active or unread alert, or unavailable I/O data. Style changes leave sampling and alert rules intact. **恢复默认** resets only the menu bar appearance.

<details>
<summary>View light and dark examples</summary>

<p align="center">
  <img src="Docs/Images/MenuStyles.png" width="45%" alt="Eight menu bar layouts with Chinese labels">
  <img src="Docs/Images/MenuStyles-Dark.png" width="45%" alt="Disk stack with blue and orange R/W labels">
</p>

</details>

## Custom ranges and process totals

Open Settings → **时间与记录** to change each of the three chart shortcuts. Choose whole minutes or hours from 1 minute to 24 hours, then click **应用**. The shortcuts affect the display only. Alert thresholds stay the same.

Click **累计** beside the live process ranking, or right-click the menu bar item and choose **进程累计读写**. The default period is a rolling 24 hours. Choose **自选** for a specific start and end within the last day.

<p align="center">
  <img src="Docs/Images/TimeRanges.png" width="45%" alt="Custom chart shortcuts and local activity settings">
  <img src="Docs/Images/ProcessTotals.png" width="45%" alt="Process totals sorted by bytes written with actual recording time">
</p>

- Click **读取**, **写入** or **进程 · 合计** to sort by bytes read, written or combined. Search by name or PID to filter both the rows and the totals.
- Turn on **合并同名** to combine processes with the same name. Exited processes retain the traffic observed while they were running.
- **已记录** shows the actual time covered. Sleep, downtime and activity before recording began cannot be reconstructed. Partial minutes are estimated. Per-process counters may differ from physical disk I/O.
- **已跳过异常计数** means an invalid counter was excluded from the selected period. DiskSee also checks existing history on load. You can keep your saved records.

## Using DiskSee

| Task | Where to look |
| --- | --- |
| Check a spike | Click the menu bar icon. Choose a chart shortcut. The defaults are 1 minute, 5 minutes and 1 hour. Hover for the values at a specific time. Blue is read, orange is write. |
| Measure the selected interval | Click **本次累计** in the footer to switch from session totals to **时段总量** (total bytes) or **时段峰值** (peak sampled speeds) for the selected chart range. |
| Find active processes | In **活跃进程**, choose **写入** (writes), **读取** (reads), **内存** (memory) or **增长** (net memory growth over up to five minutes). Right-click to copy a name and PID. Click the arrow to open Activity Monitor. |
| Check free space | **磁盘空间** shows the percentage used, remaining space and total capacity of the disk containing macOS. The live rates include all monitored disks. |
| Review a past alert | Click a diamond on the chart or filter by category in the bell panel. Each new record shows activity before the alert and tracks volume and peak rates while the alert stays active. |
| Adjust sensitivity | In settings, select **灵敏** (sensitive), **标准** (standard) or **宽松** (relaxed). Each detection category has its own switch. |
| Save space | Right-click and select **菜单栏样式** → **仅图标** for icon-only mode. Click the pin to keep the panel open. |

## Alerts

Default thresholds use decimal units. Either the sustained rate or the five-minute total can trigger an alert.

| Category | 20-second average | Last 5 minutes |
| --- | --- | --- |
| Reads | 150 MB/s | 12 GB read |
| Writes | 60 MB/s | 4 GB written |
| Operations | 3,000 reads and writes per second | — |
| Swap | Estimated 8 MB/s swapped out | Usage rises 512 MB from its low |

Sustained activity must reach half the rate threshold for at least 12 of the 20 seconds. DiskSee also checks for a sixfold increase over the previous 90–300 seconds, with minimum averages of 30 MB/s for reads or 12 MB/s for writes. While the app is running, alerts in the same category are at least 10 minutes apart.

Backups, compiles and file copies can trigger alerts. macOS may hide processes, and the kernel accounts for physical traffic differently from per-process I/O. Process names are clues. A swap alert alone cannot establish a memory leak.

## Privacy

DiskSee reads system counters locally. It requires no administrator privileges, does not inspect user file contents, never uploads monitoring data and does not stop processes.

By default, DiskSee keeps a rolling 24 hours of samples and process totals on this Mac. This includes process names, PIDs and start identifiers. Compressed blocks are saved about every ten minutes and on normal exit. Force-quitting can lose the latest unsaved interval. Under **时间与记录**, turn off **退出后保留记录** to remove saved blocks and keep new data in memory only, or choose **清空曲线和进程累计** to clear the history now.

Session totals reset on launch. Preferences and up to 50 incidents are saved separately. Use **清空** in the bell panel to clear incidents or filter by category and choose **清空此类** to remove that category only.

## Development

Building from source requires Xcode or Apple Command Line Tools with Swift 6. There are no third-party dependencies. If needed, run `xcode-select --install` first. Quit any running copy before launching a local build.

```sh
git clone https://github.com/YellowSeaa/DiskSee.git
cd DiskSee
make run
```

The local build is at `dist/DiskSee.app`.

| Command | Result |
| --- | --- |
| `make test` | Run detector, sampling, process and chart tests |
| `make build` | Build and verify an ad hoc signed app for the current Mac architecture |
| `make universal` | Build `dist/universal/DiskSee.app` for both Apple silicon and Intel Macs |
| `make package` | Create and verify the universal DMG, ZIP and SHA-256 checksums in `dist/release/` |
| `make run` | Build and launch DiskSee |
| `make profile` | Measure the running app’s CPU use, physical memory footprint and attributed disk writes for 30 seconds |
| `make preview` | Render sample screens in `.build/previews/` |

[Report an issue](https://github.com/YellowSeaa/DiskSee/issues) or read the [contributing guide](CONTRIBUTING.md).

## Friends

[https://linux.do](https://linux.do)

## License

[MIT](LICENSE) © 2026 YellowSeaa
