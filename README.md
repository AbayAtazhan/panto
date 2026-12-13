# Panto

A native screen recorder and video editor for macOS 15+. Turn clicks or a shortcut into smooth zooms, adjust the result on a timeline, and export an MP4. Free under the MIT license, with no account, subscription or watermark.

[Русский](README.ru.md) · [简体中文](README.zh-CN.md) · [Published releases](../../releases/latest)

<img src="docs/screenshot.png" width="582" alt="Panto recording controls">

## Try the 0.7.0 preview

This README describes the development build. Published releases may have fewer features. To install from a trusted DMG, open the image and drag Panto into Applications. Local builds have a development or ad-hoc signature. If macOS cannot verify a download, build from source or use a notarized release when available.

With Swift 6 and the Xcode Command Line Tools, run `make run` from the repository. Use `make dmg` to create a disk image in `build/`. The default build uses Apple frameworks only.

## Record a demo

1. Choose a display, window, application or rectangular area. Use the eye button to preview the selected source. Clean desktop tries to exclude Finder desktop icons and Notification Center on display and area captures. Check the preview before recording sensitive material.
2. Select system audio, microphone and camera as needed. Choose clicks, a global shortcut (default ⌥⌘Z), or both. The settings button collapses the extra controls.
3. Press ⌘R in the recorder. Grant screen recording access when prompted and reopen Panto if requested. Cancel during the three-second countdown, or turn it off in settings.
4. Pause, resume, add a zoom or stop from the menu bar or floating controls. The notch option falls back to a floating bar on displays without a notch.

## Edit and export

- Click a point in the video to place a zoom. Drag its block to move it. Select a block to set its strength and duration. Use ⌘Z and ⇧⌘Z to undo and redo edits.
- Magnify the timeline to work on short sections. In **Trim**, remove the beginning or end, or set a cut start and remove up to the playhead. The original stays intact.
- Set the background, margins, corner radius and shadow. Change the cursor style, smooth motion, hide it while idle and toggle click rings. Resize or hide a recorded camera overlay.
- Generate editable captions from an audio track in English, Russian or Mandarin Chinese when macOS supports local recognition for the language. With two audio tracks Panto initially selects track 2, usually the microphone.
- Choose **Preview** to review the finished composition. Export in the original dimensions, 1920 × 1080 (Bilibili), 1080 × 1920 (Douyin), 1080 × 1440 (Xiaohongshu) or 1080 × 1080. The picture fits inside the canvas. Export mixes the audio tracks and creates a new MP4 alongside the source.

![Synthetic zoom demonstration](docs/demo.gif)

## Reopen your work

**Projects** lists up to 15 recent videos. Use ⌘O to open a local MOV or MP4. Panto autosaves edits and tries to reopen the last editor project after an unexpected exit. An interrupted recording may be incomplete.

Recordings live in `~/Movies/Panto/`. Keep the original and any matching `.camera.mov` together at their original paths. With **Editable cursor** enabled, the raw movie omits the pointer. Its motion and your edits are stored in `~/Library/Application Support/Panto/Projects/`. Back up both locations. Removing an item from Recents only clears the shortcut.

Recording, editing and export work offline. Update checks are optional and disabled by default. See [privacy and reporting](SECURITY.md).

## Development

- `make selftest` exercises recording, pause timing, audio, edits, autosave, preview and export with synthetic media.
- `make stress` exercises accelerated one-hour and three-hour timelines.
- `make test` runs XCTest with full Xcode.

See [architecture and release steps](docs/architecture.md), [contributing](CONTRIBUTING.md) and [changelog](CHANGELOG.md).
