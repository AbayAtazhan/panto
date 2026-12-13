import AppKit
import SwiftUI

/// Floating recording controls. The app is excluded from the capture, so this
/// panel never ends up in the video.
final class ZoomCounter: ObservableObject {
    @Published var count = 0
    @Published var paused: Date?
    @Published var excluded = 0.0
    @Published var level = 0.0
    var togglePause: () -> Void = {}

    func elapsed(_ date: Date) -> String {
        let value = Int(max(0, (paused ?? Date()).timeIntervalSince(date) - excluded))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

final class HUDController {
    private var panel: NSPanel?

    func show(counter: ZoomCounter, startedAt: Date, on screen: NSScreen?, onZoom: @escaping () -> Void, onStop: @escaping () -> Void) {
        hide()
        let view = HUDView(counter: counter, startedAt: startedAt, onZoom: onZoom, onStop: onStop)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 348, height: 54)

        let panel = NSPanel(
            contentRect: hosting.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.contentView = hosting
        self.panel = panel

        if let target = screen ?? NSScreen.main {
            let frame = target.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - 174, y: frame.minY + 64))
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct HUDView: View {
    @ObservedObject var counter: ZoomCounter
    let startedAt: Date
    let onZoom: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(counter.paused == nil ? Color.red : .orange)
                    .frame(width: 8, height: 8)
                RecordingClock(counter: counter, start: startedAt)
                if counter.count > 0 {
                    Text("\(counter.count)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange))
                        .foregroundStyle(.black)
                }
            }

            Divider().frame(height: 20)

            Button(action: onZoom) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.magnifyingglass")
                    Text("Zoom")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())

            Divider().frame(height: 20)

            PauseControl(counter: counter)
            Button(action: onStop) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(.red, in: Circle())
            }
            .accessibilityLabel("Stop and edit")
            .buttonStyle(.plain)
            .contentShape(Rectangle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.78))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        )
        .padding(4)
    }
}

struct RecordingClock: View {
    @ObservedObject var counter: ZoomCounter
    let start: Date
    var body: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Text(counter.elapsed(start)).font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
        .foregroundStyle(counter.paused == nil ? Color.white : .orange)
    }
}

struct PauseControl: View {
    @ObservedObject var counter: ZoomCounter
    var body: some View {
        Button(action: counter.togglePause) {
            Label(counter.paused == nil ? "Pause" : "Resume", systemImage: counter.paused == nil ? "pause.fill" : "play.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.18), in: Circle())
        }.buttonStyle(.plain)
        .help(counter.paused == nil ? "Pause" : "Resume")
        if counter.level > 0 {
            Capsule().fill(.green).frame(width: 4, height: max(2, 22 * counter.level))
                .frame(height: 24, alignment: .bottom)
        }
    }
}
