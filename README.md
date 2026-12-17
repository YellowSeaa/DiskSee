<p align="center">
  <img src="Docs/Images/AppIcon.png" width="96" alt="DiskSee 图标">
</p>

<h1 align="center">DiskSee</h1>

<p align="center">在 Mac 菜单栏看实时磁盘读写，查最近 24 小时哪些进程读写最多。</p>

<p align="center">
  <a href="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml"><img src="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml/badge.svg?branch=main" alt="macOS 测试与打包"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-297660" alt="MIT 许可证"></a>
</p>

<p align="center">
  简体中文 · <a href="README.en.md">English</a> · <a href="https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.dmg">下载 Mac 版</a> · <a href="#快速开始">安装指南</a> · <a href="Docs/Monitoring.md">检测规则</a>
</p>

<p align="center">
  <img src="Docs/Images/Overview.png" width="45%" alt="浅色概览，显示读写速度、趋势、进程排行和内存压力">
  <img src="Docs/Images/History.png" width="45%" alt="深色异常记录，展开一次持续高速写入的详情">
</p>

<p align="center"><sub>实时概览与异常回看，截图使用演示数据。<a href="Docs/Images/Overview-Dark.png">查看深色概览</a> · <a href="Docs/Images/Growth.png">内存增长与异常标记</a></sub></p>

DiskSee 是用 Swift、SwiftUI 和 AppKit 编写的原生 macOS 菜单栏应用。它把读取、写入、操作次数和 Swap 分开监测。即使内存压力正常，某个应用突然开始大量写入，你也能收到提醒。

## 快速开始

支持 **macOS 14 及以上版本**，兼容 Apple 芯片和 Intel Mac。界面为简体中文。以下安装方式任选一种，无需 Xcode。

**直接下载**　[下载 DMG](https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.dmg)，打开后将 DiskSee 拖入「应用程序」。也可以下载 [ZIP](https://github.com/YellowSeaa/DiskSee/releases/latest/download/DiskSee-macOS-universal.zip) 并解压。[发布页](https://github.com/YellowSeaa/DiskSee/releases/latest) 提供两个文件的 SHA-256 校验值。

**Homebrew**　通过[项目维护的安装源](https://github.com/YellowSeaa/homebrew-tap)安装。在终端运行以下命令即可。

```sh
brew install --cask yellowseaa/tap/disksee
```

**首次打开**　从「应用程序」打开 DiskSee。下载版和 Homebrew 版使用同一份应用，只有临时签名，未经 Apple 公证。如果 macOS 提示无法验证开发者，请先确认来源。确认信任后，可按 [Apple 的说明](https://support.apple.com/zh-cn/102445)，在「系统设置 → 隐私与安全性」中为 DiskSee 选择「仍要打开」。也可以[从源码构建](#开发与贡献)。

启动后，在菜单栏找到硬盘图标。默认双行显示，**上行「读」是磁盘读取，下行「写」是磁盘写入**。K、M、G 分别代表 KB/s、MB/s、GB/s。DiskSee 没有单独的 Dock 图标。系统通知和登录时启动默认关闭，可在齿轮菜单中开启。

**更新与卸载**　先右键点击菜单栏图标，退出 DiskSee。手动安装的用户可用新版本替换旧应用。改用 Homebrew 前，请先移走手动安装的副本，避免同时出现两份。普通卸载会保留设置、异常记录和已保存的本机活动数据。

| Homebrew 操作 | 命令 |
| --- | --- |
| 更新 | `brew update && brew upgrade --cask yellowseaa/tap/disksee` |
| 卸载 | `brew uninstall --cask yellowseaa/tap/disksee` |

## 菜单栏样式

点击齿轮 → **菜单栏样式**，顶部可实时预览，选择后立即生效。右键点击菜单栏图标也可以快速切换布局。搭配硬盘、盘片或叠盘图标，选择「读 / 写」或「R / W」。开启双色读写后，读取标记为蓝色，写入标记为橙色。

| 布局 | 适合的情况 |
| --- | --- |
| 双行读写、横排读写 | 同时看两种速度。双行更省空间，横排字号更大。 |
| 只看读取、只看写入、读写合计 | 关注某个方向的速度，或看两个方向加起来的总速度。 |
| 活动图 | 看最近 30 秒的变化。上方为读取，下方为写入，每列约 2 秒，两行共用刻度。 |
| 磁盘占用、仅图标 | 关注安装 macOS 的磁盘已用空间，或只保留图标。将指针移到图标上仍能看到读写速度。 |

图标上的橙色小圆点提示有当前提醒、未读记录或读写数据不可用。切换样式不影响检测规则和采样频率。「恢复默认」只重置菜单栏外观。

<details>
<summary>查看浅色和深色样式预览</summary>

<p align="center">
  <img src="Docs/Images/MenuStyles.png" width="45%" alt="八款菜单栏布局和中文读写标记">
  <img src="Docs/Images/MenuStyles-Dark.png" width="45%" alt="叠盘图标和双色 R/W 标记">
</p>

</details>

## 自定义时段和进程累计

打开齿轮 → **时间与记录**，分别设置曲线下方三个按钮的时长，每项可选 1 分钟至 24 小时。比如想看最近 15 分钟、2 小时和 24 小时，依次填入三个数，选好单位，再点「应用」。这些按钮只改变查看范围，提醒规则保持不变。

在「活跃进程」旁点 **累计**，或右键点击菜单栏图标，选择「进程累计读写」。默认查看最近 24 小时，也能点「自选」指定过去一天内的起止时间。

<p align="center">
  <img src="Docs/Images/TimeRanges.png" width="45%" alt="自定义曲线快捷时段和本地记录设置">
  <img src="Docs/Images/ProcessTotals.png" width="45%" alt="按写入量排序的进程累计读写和实际记录时长">
</p>

- 点「读取」「写入」或「进程 · 合计」按对应的字节数排序。搜索名称或 PID 可以筛选进程，顶部总量也会跟着更新。
- 「合并同名」把名称相同的进程加在一起。已退出的进程也保留已观察到的读写量。
- 「已记录」表示实际覆盖时长。首次开始记录前、退出或休眠期间的数据无法补录。进程统计与磁盘实测总量可能不同，详见[统计口径](Docs/Monitoring.md)。
- 如果出现「已跳过异常计数」，该时段的累计量只包含有效的读写。新版读取旧记录时也会排除异常值，无需清空历史。

## 使用指南

| 想了解什么 | 怎么看 |
| --- | --- |
| 现在有多忙 | 点击菜单栏图标，选择曲线下方的时段。默认是 1 分钟、5 分钟和 1 小时。蓝色表示读取，橙色表示写入。把鼠标移到曲线上查看当时的速度。 |
| 这段时间写了多少 | 点面板底部的「本次累计」，切到「时段总量」或「时段峰值」。切换曲线范围时，数字会一起更新。 |
| 哪些程序在活动 | 切换写入、读取、内存排行，或点「增长」看最近约 5 分钟内存净增最多的进程。右键复制进程名和 PID，点箭头打开「活动监视器」。 |
| 磁盘还剩多少空间 | 「磁盘空间」显示安装 macOS 的磁盘已用百分比、剩余空间和总容量。上方读写速度汇总所有可监测的磁盘。 |
| 刚才发生了什么 | 点曲线上的菱形标记，或在铃铛面板按类型筛选。展开记录可查看触发前的曲线和内存压力，以及触发后监测到的累计量和峰值。 |
| 提醒太频繁 | 点齿轮选择「宽松」，也可以单独关闭某类提醒。 |
| 菜单栏空间有限 | 右键点击图标，选择「菜单栏样式」→「仅图标」。想持续观察曲线时，点击图钉固定面板。 |

## 什么时候会提醒

- **读取或写入量大**。分别检查持续高速、短时间累计量，以及相对前几分钟的突然加速。
- **访问频繁**。统计每秒完成的读写次数，也能发现大量小文件操作。
- **Swap 活跃**。检查内存是否持续换出，或 Swap 占用是否快速增加。

复制、备份和编译也可能触发提醒。进程排行只覆盖 macOS 允许查看的进程，无法据此断定原因，单次 Swap 提醒也无法证明内存泄漏。详见[默认阈值、计算方法和排查示例](Docs/Monitoring.md)。

## 隐私与权限

DiskSee 在本机读取系统计数器，无需管理员权限。它不读取用户文件内容，不上传监控数据，也不会自动结束进程。

默认在本机保留最近 24 小时的曲线和进程读写统计，包含进程名、PID 和启动时间标识。约每 10 分钟及正常退出时压缩保存，强制退出可能丢失尚未保存的部分。齿轮 →「时间与记录」可以关闭「退出后保留记录」或清空曲线和进程累计。

「本次累计」从每次打开 DiskSee 重新计数。设置和最近 50 条异常记录单独保存在本机。清空曲线和进程累计不会删除异常记录，后者可在铃铛面板按类别或全部清空。

## 开发与贡献

从源码构建需要带 Swift 6 的 Xcode 或 Apple Command Line Tools，无第三方依赖。如果还没有开发工具，可先运行 `xcode-select --install`。

```sh
git clone https://github.com/YellowSeaa/DiskSee.git
cd DiskSee
make run
```

构建产物位于 `dist/DiskSee.app`。打开本地构建前，请退出正在运行的版本。

| 命令 | 用途 |
| --- | --- |
| `make test` | 运行检测规则、系统采样、进程和历史曲线测试 |
| `make build` | 构建当前 Mac 架构的应用并验证本机临时签名 |
| `make universal` | 生成同时支持 Apple Silicon 和 Intel 的 `dist/universal/DiskSee.app` |
| `make package` | 在 `dist/release/` 生成并验证通用版 DMG、ZIP 和 SHA-256 校验文件 |
| `make run` | 构建并打开应用 |
| `make profile` | 测量运行中的 DiskSee，默认用 30 秒统计 CPU、内存和进程写入量 |
| `make preview` | 用演示数据在 `.build/previews/` 渲染界面 |

欢迎[报告问题](https://github.com/YellowSeaa/DiskSee/issues)或提交 Pull Request。代码目录和截图更新方法见[贡献指南](CONTRIBUTING.md)。

## 友链

[https://linux.do](https://linux.do)

## 许可证

[MIT](LICENSE) © 2026 YellowSeaa
