<p align="center">
  <img src="Docs/Images/AppIcon.png" width="96" alt="DiskSee 图标">
</p>

<h1 align="center">DiskSee</h1>

<p align="center">在 Mac 菜单栏看磁盘读写，回看异常发生时的曲线和活跃进程。</p>

<p align="center">
  <a href="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml"><img src="https://github.com/YellowSeaa/DiskSee/actions/workflows/ci.yml/badge.svg?branch=main" alt="macOS 测试与打包"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-297660" alt="MIT 许可证"></a>
</p>

<p align="center">
  简体中文 · <a href="README.en.md">English</a> · <a href="#快速开始">快速开始</a> · <a href="Docs/Monitoring.md">检测规则</a>
</p>

<p align="center">
  <img src="Docs/Images/Overview.png" width="45%" alt="浅色概览，显示读写速度、趋势、进程排行和内存压力">
  <img src="Docs/Images/History.png" width="45%" alt="深色异常记录，展开一次持续高速写入的详情">
</p>

<p align="center"><sub>实时概览与异常回看，截图使用演示数据。<a href="Docs/Images/Overview-Dark.png">查看深色概览</a> · <a href="Docs/Images/Growth.png">内存增长与异常标记</a></sub></p>

DiskSee 是用 Swift、SwiftUI 和 AppKit 编写的原生 macOS 菜单栏应用。它把读取、写入、操作次数和 Swap 分开监测。即使内存压力正常，某个应用突然开始大量写入，你也能收到提醒。

## 快速开始

需要 **macOS 14 或更高版本**，以及带 Swift 6 的 Xcode 或 Apple Command Line Tools。应用界面为简体中文，无第三方依赖。

在终端运行以下命令。如果还没有开发工具，先运行 `xcode-select --install`，等安装完成后再继续。

```sh
git clone https://github.com/YellowSeaa/DiskSee.git
cd DiskSee
make run
```

启动后，在 Mac 菜单栏找到硬盘图标。默认双行显示，**上行「读」是磁盘读取，下行「写」是磁盘写入**。K、M、G 分别代表 KB/s、MB/s、GB/s。DiskSee 没有单独的 Dock 图标。

构建产物是 `dist/DiskSee.app`。如果打算长期使用，先右键点击菜单栏读数退出应用，再将它拖到「应用程序」文件夹并重新打开。系统通知和登录时启动默认关闭，可在齿轮菜单中开启。

## 菜单栏样式

点击齿轮 → **菜单栏样式**，顶部可实时预览，选择后立即生效。右键点击菜单栏图标也可以快速切换布局。搭配硬盘、盘片或叠盘图标，选择「读 / 写」或「R / W」。开启双色读写后，读取标记为蓝色，写入标记为橙色。

| 布局 | 适合的情况 |
| --- | --- |
| 双行读写、横排读写 | 同时看两种速度。双行更省空间，横排字号更大。 |
| 只看读取、只看写入、读写合计 | 关注某个方向的速度，或看两个方向加起来的总速度。 |
| 活动图 | 看最近 30 秒的变化。上方为读取，下方为写入，每列约 2 秒，两行共用刻度。 |
| 启动盘占用、仅图标 | 关注启动盘已用空间，或只保留图标。将指针移到图标上仍能看到读写速度。 |

图标上的橙色小圆点提示有当前提醒、未读记录或读写数据不可用。切换样式不影响检测规则和采样频率。「恢复默认」只重置菜单栏外观。

<details>
<summary>查看浅色和深色样式预览</summary>

<p align="center">
  <img src="Docs/Images/MenuStyles.png" width="45%" alt="八款菜单栏布局和中文读写标记">
  <img src="Docs/Images/MenuStyles-Dark.png" width="45%" alt="叠盘图标和双色 R/W 标记">
</p>

</details>

## 使用指南

| 想了解什么 | 怎么看 |
| --- | --- |
| 现在有多忙 | 点击菜单栏图标，查看最近 1 分钟、5 分钟或 1 小时的曲线。蓝色表示读取，橙色表示写入。把鼠标移到曲线上查看当时的速度。 |
| 这段时间写了多少 | 点面板底部的「本次累计」，切到「时段总量」或「时段峰值」。切换曲线范围时，数字会一起更新。 |
| 哪些程序在活动 | 切换写入、读取、内存排行，或点「增长」看最近约 5 分钟内存净增最多的进程。右键复制进程名和 PID，点箭头打开「活动监视器」。 |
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

实时曲线最多保留 1 小时，退出后清空。设置和最近 50 条异常记录保存在本机，记录可能包含进程名和 PID。可在「异常记录」清空历史，也可以先筛选，再点「清空此类」。

## 开发与贡献

| 命令 | 用途 |
| --- | --- |
| `make test` | 运行检测规则、系统采样、进程和历史曲线测试 |
| `make build` | 构建当前 Mac 架构的应用并验证本机临时签名 |
| `make universal` | 生成同时支持 Apple Silicon 和 Intel 的 `dist/universal/DiskSee.app` |
| `make run` | 构建并打开应用 |
| `make profile` | 测量运行中的 DiskSee，默认用 30 秒统计 CPU、内存和进程写入量 |
| `make preview` | 用演示数据在 `.build/previews/` 渲染界面 |

欢迎[报告问题](https://github.com/YellowSeaa/DiskSee/issues)或提交 Pull Request。代码目录和截图更新方法见[贡献指南](CONTRIBUTING.md)。

## 许可证

[MIT](LICENSE) © 2026 YellowSeaa
