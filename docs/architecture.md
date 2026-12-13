# Panto architecture

Panto is a native Swift package for macOS 15 and later. Recording, editing and rendering run locally. The default build uses system frameworks. Distribution builds can opt into Sparkle.

## Capture

`AppState` coordinates the recorder window, countdown, menu bar, HUD, permissions and editor. `CaptureTarget` resolves the selected display, window, application or rectangle into an SCContentFilter and stream configuration. ScreenCaptureKit coordinates use a top-left origin. Mouse events are converted from AppKit screen coordinates into fractions of the capture rectangle. The window tracker refreshes the window bounds during recording.

`CaptureOutput` serializes display, system audio, microphone and camera callbacks. Each recording owns its own AVAssetWriter. Panto requests up to 60 frames per second and writes an HEVC MOV. System sound and voice use separate stereo and mono AAC inputs at 48 kHz. The optional camera records to a separate 720p H.264 MOV.

The first complete video frame sets the origin. `CaptureClock` removes paused intervals, rejecting late samples from the previous interval. Pause leaves device sessions active. Stop holds the last complete frame until the end of a static scene and rejects late callbacks. Capture failure, a missing display or a display mode change ends the recording.

## Projects and editing

`ProjectStore` hashes the resolved source path for the project filename. It checks size and modification time before restoring edits. The JSON document holds the source URL, playhead, cuts, zooms, framing and captions. A separate binary property list stores pointer samples and camera metadata. These files are local and unencrypted. Moving the source breaks the association.

`EditorModel` keeps up to 64 undo checkpoints, debounces saves by 350 ms and flushes when closing. An active-project path allows one recovery attempt after an unexpected exit from the editor. This covers saved edits to finished media. In-progress writer sessions are outside this recovery mechanism.

`Captioning` extracts up to 48 seconds of the chosen audio track per temporary M4A, requests on-device recognition and maps phrases back to source timestamps. Each temporary file is removed when its chunk finishes.

## Rendering

`CutList` merges overlapping exclusions into retained spans. `Renderer.prepare` constructs matching video, audio and optional camera segments. Preview and export share the same composition and audio mix.

`CameraPath` computes changes to the zoom transform at 60 Hz, skipping idle intervals. The viewport is bounded before and after smoothing the centre. `PointerPath` smooths nearby observations while keeping click positions fixed. The Core Image compositor maps output time to source time, applies orientation, zoom and cursor effects, fits the picture into the selected canvas, and draws camera and subtitle layers.

AVAssetExportSession writes a temporary MP4 in the source folder, then moves it to an unused name after success. Cancellation cleans up the temporary output.

## Verification

| Command | Coverage |
| --- | --- |
| `make selftest` | Synthetic media, camera bounds, preference migration, pause timing, separate and mixed audio, cancellation, editing, recovery and vertical output |
| `make stress` | Accelerated 640 × 360 timelines of 1 h at 60 fps and 3 h at 2 fps, pointer events, zooms and sampled renders |
| `make test` | XCTest zoom math suite with full Xcode |
| `open -n -W --stdout "$PWD/build/window-test.log" build/Panto.app --args --window-selftest` | Real ScreenCaptureKit capture of a test panel and a cropped layer of the test process with audio and cursor disabled. Requires existing screen recording permission. |

The stress check exercises timestamps, writer throughput and long timelines. Hardware qualification still requires continuous wall-clock capture with the intended displays, microphone, camera and disk.

## Builds and updates

`make app` packages the executable, localized resources and icon, using a local Panto Dev certificate when available and an ad-hoc signature otherwise. The build preserves existing privacy settings. `make dmg` verifies the staged app before creating the drag-to-Applications image.

The standard updater checks the public GitHub Releases API on request. Automatic checks are opt-in and limited to once a day after a successful check. The user can open the release page.

For a distribution build, set `PANTO_UPDATES=1`, `PANTO_FEED_URL` to the HTTPS appcast and `PANTO_UPDATE_KEY` to its public EdDSA key before building. The optional manifest uses Sparkle 2.10.1 and a separate build directory. Keep private signing keys outside the repository. Configure and test signed appcasts and archives following the [Sparkle documentation](https://sparkle-project.org/documentation/) before enabling a feed for users.

`scripts/notarize.sh` is an explicit online release operation. It needs a Developer ID Application identity in `PANTO_SIGN_ID` and an existing notarytool keychain profile in `PANTO_NOTARY_PROFILE`. The script submits the zipped app and signed DMG to Apple, staples tickets and verifies them. It does not publish the release or appcast.
