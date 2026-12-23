<p align="center"><img src="press/icon.png" width="96" alt="Panto"></p>
<h1 align="center">Panto</h1>
<p align="center"><strong>Record a Mac demo. Let the camera follow your clicks.</strong></p>
<p align="center">0.7.0 · macOS 15+ · Swift · MIT</p>
<p align="center"><a href="https://github.com/AbayAtazhan/panto/actions/workflows/build.yml"><img src="https://github.com/AbayAtazhan/panto/actions/workflows/build.yml/badge.svg?branch=main" alt="Build and test"></a></p>

English · [Русский](README.ru.md) · [简体中文](README.zh-CN.md)

Panto records your screen, turns clicks and shortcuts into smooth zooms, and lets you fine-tune each move before you export. The native Mac app works offline, with no account, subscription or watermark.

<p align="center"><img src="docs/demo.gif" width="760" alt="Synthetic demo of two automatic zooms"></p>

## Download Panto 0.7.0

**[Download DMG](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/Panto.dmg)** · [ZIP archive](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/Panto.zip) · [Checksums](https://github.com/AbayAtazhan/panto/releases/download/v0.7.0/SHA256SUMS.txt) · [Release notes](https://github.com/AbayAtazhan/panto/releases/tag/v0.7.0)

For **Apple Silicon and Intel Macs running macOS 15 or later**. Open the DMG and drag Panto into Applications.

Panto **has not been notarized by Apple** yet, so macOS blocks the first launch of a downloaded copy. To allow it, try to open Panto once, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** ([Apple’s guide](https://support.apple.com/guide/mac-help/mh40616/mac)). Do this only if you trust the source.

The [install script](install.sh) downloads the same DMG, checks its SHA-256 and copies the app into Applications:

```sh
curl -fsSL https://raw.githubusercontent.com/AbayAtazhan/panto/main/install.sh | bash
```

Homebrew also works and needs the same **Open Anyway** step:

```sh
brew install --cask AbayAtazhan/panto/panto
```

Or build from the tagged source with Swift 6 and Xcode Command Line Tools:

```sh
git clone --branch v0.7.0 --depth 1 https://github.com/AbayAtazhan/panto.git
cd panto
make run
```

## Record a demo

<p align="center"><img src="docs/screenshot.png" width="582" alt="Recording controls"></p>

1. Choose a display, window, application or rectangular area. Use the eye button to preview the selected source. Clean desktop tries to exclude Finder desktop icons and Notification Center on display and area captures. Check the preview before recording sensitive material.
2. Select system audio, microphone and camera as needed. Choose clicks, a global shortcut (default ⌥⌘Z), or both. The settings button collapses the extra controls.
3. Press ⌘R in the recorder. Grant screen recording access when prompted and reopen Panto if requested. Cancel during the three-second countdown, or turn it off in settings.
4. Pause, resume, add a zoom or stop from the menu bar or floating controls. The notch option falls back to a floating bar on displays without a notch.

With multiple displays connected, select **All displays** to save a separate movie per display. The selected display gets the microphone, system audio and camera. The other recordings appear in Projects.

## Edit and export

- Choose Off, Natural or Snappy motion in the editor. Set microphone gain before recording. When a project has two audio tracks, you can lower the first track automatically while the second contains narration.
- Click a point in the video to place a zoom. Drag its block to move it. Select a block to set its strength and duration. Use ⌘Z and ⇧⌘Z to undo and redo edits.
- Magnify the timeline to work on short sections. In **Trim**, remove the beginning or end, or set a cut start and remove up to the playhead. The original stays intact.
- Set the background, margins, corner radius and shadow. Change the cursor style, smooth motion, hide it while idle and toggle click rings. Resize or hide a recorded camera overlay.
- Generate editable captions from an audio track in English, Russian or Mandarin Chinese when macOS supports local recognition for the language. With two audio tracks Panto initially selects track 2, usually the microphone.
- Choose **Preview** to review the finished composition. Keep the original size or select a preset. The picture fits inside the canvas. Export mixes the audio tracks and creates a new MP4 alongside the source.

### Export sizes

| Canvas | Pixels |
| --- | --- |
| YouTube, Bilibili · 16∶9 | 1920 × 1080 |
| TikTok, Reels, Douyin · 9∶16 | 1080 × 1920 |
| Portrait, Xiaohongshu · 3∶4 | 1080 × 1440 |
| Square · 1∶1 | 1080 × 1080 |

## Reopen your work

**Projects** lists up to 15 recent videos. Use ⌘O to open a local MOV or MP4. Panto autosaves edits and tries to reopen the last editor project after an unexpected exit. If capture stops unexpectedly, check Projects for the last saved fragments. The last seconds, zooms, cursor data and camera alignment may be missing.

Recordings live in `~/Movies/Panto/`. Keep the original and any matching `.camera.mov` together at their original paths. With **Editable cursor** enabled, the raw movie omits the pointer. Its motion and your edits are stored in `~/Library/Application Support/Panto/Projects/`. Back up both locations. Removing an item from Recents only clears the shortcut.

Recording, editing and export work offline. The downloadable app uses a signed Sparkle feed for updates. The standard source build checks GitHub Releases. Automatic checks start disabled.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Start recording in the recorder window | <kbd>⌘R</kbd> |
| Add a zoom while recording in shortcut mode | <kbd>⌥⌘Z</kbd> |
| Open a MOV or MP4 | <kbd>⌘O</kbd> |
| Save the current project | <kbd>⌘S</kbd> |
| Undo / redo | <kbd>⌘Z / ⇧⌘Z</kbd> |

## Development

Run `make selftest` with synthetic footage or `make stress` for accelerated one-hour and three-hour timelines. The XCTest suite requires full Xcode and runs with `make test`.

[Architecture](docs/architecture.md) · [Contributing](CONTRIBUTING.md) · [Privacy](SECURITY.md) · [License](LICENSE)
