# Changelog

All notable changes to Panto. Format: [Keep a Changelog](https://keepachangelog.com),
versioning: [SemVer](https://semver.org).

## [Unreleased]

## [0.7.1] — 2026-12-29

### Fixed
- A video whose modification date changed, for example after restoring a backup, opens with its edits.
  Edits that cannot be read are kept as a backup and no longer block the video from opening.
- The pointer and clicks at the very top edge of a display are recorded.
- A screen change that coincided with the static-screen heartbeat or a busy encoder could be missing until
  the next change.
- The display no longer sleeps during a recording, and App Nap no longer slows pointer sampling.
- Panto explains what to do when Screen Recording is allowed but does not work, and can reset the access itself.
- The release script requires a stable signing certificate, so updates signed with the same one should keep the
  Screen Recording permission. 0.7.1 was signed on a build server with a temporary certificate: updating to it,
  and from it to the next version, needs the permission to be allowed again.
- Clearing a caption hides it instead of leaving an empty black box.
- A deleted camera file shows how to continue instead of a generic error.
- The Homebrew tap no longer deletes recordings on `brew uninstall --zap`.

### Changed
- Export sizes are labelled for YouTube, TikTok and Reels in English and Russian.
- The README explains the installer, Homebrew and how to allow the app in System Settings.

## [0.7.0] — 2026-12-13

### Added
- Display, window, app and area capture, a countdown, pause, optional webcam and microphone meter.
- Separate files for multiple displays, adjustable microphone gain and narration ducking.
- Off, Natural and Snappy motion profiles, periodic movie fragments and interrupted-recording shortcuts.
- Universal macOS downloads, signed Sparkle update feed and automatic CI checks.
- Autosaved local projects, editable cursor, cuts, individual zoom controls, canvas styles and social export presets.
- Simplified Chinese UI, local captions, optional update checks and accelerated long-session tests.
- Russian interface, grouped recording settings and a single controls picker.
- Open local MOV and MP4 recordings, preview zooms, undo and redo block edits, and cancel export.
- Synthetic checks for static video, separate audio tracks, mixing, timeline bounds and file preservation.

### Fixed
- Refresh a static window on resume. A frame-color regression check covers the elapsed pause.
- The installer checks the release digest before replacing Panto. Homebrew cleanup preserves recordings.
- Capture now uses backing pixels on Retina displays and serializes video, system audio and microphone samples.
- A stopped stream or changed display ends the session. Shortcuts are released after recording.
- Export creates an MP4 even without zooms, preserves previous files and keeps the camera inside the frame.
- Builds preserve privacy permissions.

## [0.6.0] — 2026-11-02

### Changed
- “Notch controls” and “Floating controls” are now an exclusive choice: turning one on turns the
  other off. On Macs without a notch the floating bar is used automatically.
- Homebrew: the app is available from a tap, `brew install --cask AbayAtazhan/panto/panto`.

## [0.5.2] — 2026-11-02

### Fixed
- The footer showed `v0.4`; the version now comes from the bundle.
- README still claimed there was no microphone and did not mention the notch controls.
- Placeholder support email addresses removed from SECURITY and CODE_OF_CONDUCT.
- Homebrew cask pointed at 0.3.0 with an empty sha256.

## [0.5.1] — 2026-10-30

### Fixed
- Crash when moving the pointer off the notch controls: resizing the SwiftUI hosting view under
  the cursor threw inside AppKit's layout pass (SIGTRAP). The HUD is now two fixed-size panels
  with a polling hit-test, no window resizing and no tracking areas.
- The expanded panel no longer disappears while the pointer comes back during its fade-out.

## [0.5.0] — 2026-10-30

### Added
- **Notch controls**: a black strip that hangs under the MacBook notch, showing REC, the timer
  and the zoom counter; hover it to expand Zoom / Stop. Falls back to the floating bar on Macs
  without a notch.

## [0.4.2] — 2026-10-30

### Fixed
- The floating recording bar now appears on the display being recorded, not on the main one.
- A hotkey press with the pointer on another display is ignored instead of zooming to a corner.

## [0.4.1] — 2026-10-30

### Added
- Real UI screenshot in the README, demo video (`docs/demo.mp4`).
- `Read me.txt` with first-launch steps inside the DMG.
- `CODE_OF_CONDUCT.md`, `.swift-format`, `make format` / `make lint`, Chinese README.

### Changed
- DMG copies are ad-hoc signed so Gatekeeper shows the standard “unidentified developer”
  prompt instead of a missing-signature error.
- Hotkey field uses a proportional font so ⌥⌘Z is readable.

## [0.4.0] — 2026-10-30

### Changed
- Redesigned the main window: material cards, icon rows, status pill, hover states.
- Version and release notes now live in the footer.

### Added
- Unit tests for the zoom timeline math (`Tests/PantoTests`, runs in CI).
- `CONTRIBUTING.md`, `SECURITY.md`, issue/PR templates, `Makefile`, architecture notes.
- CI now runs `swift test` before bundling.

## [0.3.1] — 2026-10-30

### Fixed
- Global hotkey beeped but never added a zoom: the Carbon handler was installed before the app
  had an event target. Installed lazily now, with status checks and a log.
- Duplicate `Panto.app` in Spotlight/Launchpad: `make_dmg.sh` left its staging copy behind.

### Added
- Live zoom counter in the floating recording bar.
- Diagnostics log at `~/Library/Logs/Panto.log`.

## [0.3.0] — 2026-10-30

### Added
- Microphone voiceover as a separate AAC track, mixed with system audio on export.
- DMG builds (`scripts/make_dmg.sh`), GitHub Releases workflow, one-line `install.sh`.
- `scripts/setup_signing.sh`: a trusted local code-signing identity so Screen Recording survives
  rebuilds.

## [0.2.0] — 2026-10-29

### Added
- Configurable global hotkey, floating REC bar with a Zoom button, menu bar “Zoom Now”.
- Manual zoom timeline: add, drag and delete zooms, preview, export.
- System audio capture.
- Native-resolution HEVC capture (no downscale), Rec.709 colour.

### Fixed
- Screen Recording permission lost after every rebuild (ad-hoc cdhash).

## [0.1.0] — 2026-10-29

### Added
- First public build: ScreenCaptureKit recording, click-driven auto-zoom, synthetic self-test.
