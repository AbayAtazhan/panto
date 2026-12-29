# Security and privacy

Report vulnerabilities privately using GitHub’s **Security → Advisories → Report a vulnerability**. Avoid posting recordings, local file paths or private project files in public reports.

## Data on this Mac

| Data | Use and location |
| --- | --- |
| Screen and optional system audio | Preview or record the selected source. Recordings are saved in `~/Movies/Panto/`. |
| Microphone | Optional narration recorded as a separate track in the original MOV. |
| Camera | Optional separate `.camera.mov` alongside the screen recording. Hiding the overlay leaves this file intact. |
| Pointer and zooms | During capture Panto monitors mouse-down events and samples pointer positions in the capture rectangle. A custom shortcut is registered only while recording in a shortcut mode. Motion and click timing may reveal interactions even with a hidden cursor. |
| Project data | `~/Library/Application Support/Panto/Projects/` contains JSON edits, captions, absolute source paths and optional binary motion files. The hash in the filename does not encrypt the contents. |
| Speech | On request, Panto uses local recognition for the selected audio track. Temporary audio chunks are removed after processing. A crash can leave temporary files behind. |
| Preferences and diagnostics | Settings, recent paths, unfinished capture paths and the open project path use UserDefaults. `~/Library/Logs/Panto.log` may contain shortcut labels, registration results and press timestamps. |

Closing an editor keeps the saved project. Removing a recent item clears the list entry. To remove a project’s data, locate its JSON by the source URL and remove the matching JSON and same-named `.motion` file. Originals, camera footage and exported MP4s are separate files. Check any backups or synced folders independently.

## Network access

Recording, editing, recognition and export stay on the Mac. There is no built-in telemetry, account or upload service. Update checks are disabled by default. Manual or enabled automatic checks contact GitHub for release metadata in standard builds. The downloadable Sparkle build and other Sparkle builds contact the configured feed and can download signed updates. Neither updater sends recordings or project files.

## Limits

Clean desktop can reduce clutter. It cannot guarantee that every notification, desktop item or sensitive interaction is hidden. System audio may contain unrelated sounds. Pause excludes samples from the output while capture devices remain active. Stop to end capture.

Development signatures are local or ad hoc. Releases from 0.7.1 use a self-signed certificate, which Apple does not vouch for. Use trusted sources and keep macOS verification enabled. Only the latest published release receives security fixes.
