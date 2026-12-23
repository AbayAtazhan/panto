<p align="center"><img src="press/icon.png" width="96" alt="Panto"></p>
<h1 align="center">Panto</h1>
<p align="center"><strong>录制 Mac 屏幕，自动放大每次点击的重点。</strong></p>
<p align="center">0.7.0 · macOS 15+ · Swift · MIT</p>
<p align="center"><a href="https://github.com/AbayAtazhan/panto/actions/workflows/build.yml"><img src="https://github.com/AbayAtazhan/panto/actions/workflows/build.yml/badge.svg?branch=main" alt="Build and test"></a></p>

[English](README.md) · [Русский](README.ru.md) · 简体中文

Panto 是一款原生 macOS 录屏和剪辑工具。用鼠标点击或快捷键触发平滑缩放，录制后再逐个调整位置、倍率和时长。支持离线使用，无需注册，没有订阅和水印。

<p align="center"><img src="docs/demo.gif" width="760" alt="模拟录屏中的两次自动缩放"></p>

## 下载 Panto 0.7.0

**[下载 DMG](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/Panto.dmg)** · [ZIP 压缩包](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/Panto.zip) · [校验值](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/SHA256SUMS.txt) · [版本说明](https://github.com/AbayAtazhan/panto/releases/tag/v0.7.0)

适用于运行 **macOS 15 或更高版本的 Apple 芯片和 Intel Mac**。打开 DMG，将 Panto 拖入「应用程序」文件夹。
Panto **尚未经过 Apple 公证**，因此 macOS 会阻止首次打开下载的版本。请先尝试打开一次 Panto，再前往「系统设置 → 隐私与安全性」，向下滚动并点按「仍要打开」（[Apple 说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)）。请仅在信任来源时这样做。

[安装脚本](install.sh)会下载同一个 DMG，校验 SHA-256，然后将应用拷贝到「应用程序」：

```sh
curl -fsSL https://raw.githubusercontent.com/AbayAtazhan/panto/main/install.sh | bash
```

也可以使用 Homebrew 安装，首次打开时同样需要在系统设置中允许：

```sh
brew install --cask AbayAtazhan/panto/panto
```

或使用 Swift 6 和 Xcode 命令行工具从该版本的源码构建：

```sh
git clone --branch v0.7.0 --depth 1 https://github.com/AbayAtazhan/panto.git
cd panto
make run
```

## 录制

<p align="center"><img src="docs/screenshot-zh.png" width="582" alt="Panto 录制控制面板"></p>

1. 选择显示器、窗口、应用或自定义区域。点按眼睛图标预览画面。整屏或区域录制时可尝试隐藏桌面图标和通知中心，录制前请确认画面中没有敏感信息。
2. 按需开启系统声音、麦克风和摄像头。选择鼠标点击、快捷键（默认 ⌥⌘Z）或两者同时触发缩放。
3. 在录制窗口按 ⌘R，按提示授予屏幕录制权限，必要时重新启动 Panto。三秒倒计时可以取消，也可以在设置中关闭。
4. 通过菜单栏或录制控制条暂停、继续、添加缩放或结束录制。停止后会自动打开编辑器。

连接多台显示器时，选择「所有显示器」即可为每台显示器单独保存视频。麦克风、系统声音和摄像头画面仅保存到所选显示器的录制中。其他视频可在「项目」中找到。

## 剪辑和导出

- 在编辑器中选择「关闭」「自然」或「灵敏」运动效果。录制前可以调整麦克风增益。使用双音轨时，可在第 2 条音轨出现旁白时自动降低第 1 条音轨的音量。
- 在画面上点击要放大的位置，拖动时间线上的缩放块以调整时间。选中缩放块后可以单独设置倍率和时长。用 ⌘Z 撤销，⇧⌘Z 重做。
- 放大时间线进行精细剪辑。可以裁掉片头或片尾，也可以标记起点，再移到终点删除中间片段。原视频会保留。
- 调整背景、边距、圆角、阴影和摄像头画面大小。可更换指针样式、平滑移动轨迹、显示点击光圈或在指针静止时自动隐藏。
- 选择音轨和语言，在本机生成字幕并校对文字。支持普通话、英语和俄语，具体取决于当前 Mac 的本地语音识别能力。双音轨录制默认选择第 2 条音轨，通常是麦克风。
- 预览成片后导出 MP4。可保留原始尺寸或选择下方预设。画面等比缩放，声音混合为一条音轨，成片保存在原视频旁边。

### 导出尺寸

| 画面比例 | 分辨率 |
| --- | --- |
| 哔哩哔哩 · 16∶9 | 1920 × 1080 |
| 抖音 · 9∶16 | 1080 × 1920 |
| 小红书 · 3∶4 | 1080 × 1440 |
| 正方形 · 1∶1 | 1080 × 1080 |

## 项目和隐私

最近项目最多显示 15 个视频。按 ⌘O 可以打开本地 MOV 或 MP4。剪辑会自动保存。应用意外退出后会尝试恢复上次打开的编辑项目。录制意外中断后，请在「项目」中检查已保存的片段。最后几秒、缩放、指针轨迹和摄像头同步信息可能丢失。

录制文件和独立的摄像头视频（`.camera.mov`）位于 `~/Movies/Panto/`。请保留原文件名和路径。开启可编辑指针后，原始 MOV 中不含指针。指针轨迹和剪辑数据保存在 `~/Library/Application Support/Panto/Projects/`。备份时请同时保存这两个目录。从最近项目移除只会清除列表记录。

录制、剪辑和导出均可离线完成。下载版通过带签名的 Sparkle 更新源检查更新。默认源码构建通过 GitHub Releases 检查更新。自动检查默认关闭。

## 快捷键

| 操作 | 按键 |
| --- | --- |
| 在录制窗口开始录制 | <kbd>⌘R</kbd> |
| 在快捷键模式下添加缩放 | <kbd>⌥⌘Z</kbd> |
| 打开 MOV 或 MP4 | <kbd>⌘O</kbd> |
| 保存项目 | <kbd>⌘S</kbd> |
| 撤销 / 重做 | <kbd>⌘Z / ⇧⌘Z</kbd> |

## 开发与测试

运行 `make selftest` 使用模拟素材测试录制和剪辑。运行 `make stress` 加速测试一小时和三小时的时间线。运行 `make test` 执行 XCTest 测试需要完整的 Xcode。

[架构](docs/architecture.md) · [参与贡献](CONTRIBUTING.md) · [隐私说明](SECURITY.md) · [许可证](LICENSE)
