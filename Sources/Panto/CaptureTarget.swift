import AppKit
import ScreenCaptureKit
import SwiftUI

enum CaptureMode: String, CaseIterable {
    case display = "Display", window = "Window", application = "App", area = "Area"
    var symbol: String {
        switch self {
        case .display: return "display"
        case .window: return "macwindow"
        case .application: return "app.dashed"
        case .area: return "viewfinder"
        }
    }
}

struct CaptureChoice: Identifiable, Hashable {
    let pid: pid_t
    let windowID: CGWindowID?
    let name: String
    var id: String { "\(pid):\(windowID ?? 0)" }
}

struct CaptureTarget: Equatable {
    var mode: CaptureMode = .display
    var choice: CaptureChoice?
    var area: CGRect?
    var clean = true

    var ready: Bool {
        switch mode {
        case .display: return true
        case .area: return area != nil
        case .application, .window: return choice != nil
        }
    }

    @MainActor
    static func list(mode: CaptureMode, displayID: CGDirectDisplayID) async throws -> [CaptureChoice] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw Recorder.RecorderError.noDisplay
        }
        var found = Set<String>()
        return content.windows.compactMap { window -> CaptureChoice? in
            guard window.windowLayer == 0, window.frame.intersects(display.frame), window.frame.width >= 32,
                  window.frame.height >= 32, let app = window.owningApplication,
                  app.processID != ProcessInfo.processInfo.processIdentifier, !app.applicationName.isEmpty else { return nil }
            let title = window.title ?? ""
            let name = mode == .window && !title.isEmpty ? "\(app.applicationName) • \(title)" : app.applicationName
            let item = CaptureChoice(pid: app.processID, windowID: mode == .window ? window.windowID : nil, name: name)
            return found.insert(item.id).inserted ? item : nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @MainActor
    func resolve(displayID: CGDirectDisplayID) async throws -> CaptureSource {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }),
              let screen = NSScreen.screens.first(where: { $0.pantoDisplayID == displayID }) else {
            throw Recorder.RecorderError.noDisplay
        }
        var frame = screen.frame
        var scale = screen.backingScaleFactor
        let filter: SCContentFilter
        let configuration = SCStreamConfiguration()
        let missing = Recorder.RecorderError.captureFailed(String(localized: "Source unavailable. Select it again."))
        switch mode {
        case .window:
            guard let choice, let window = content.windows.first(where: {
                $0.windowID == choice.windowID && $0.owningApplication?.processID == choice.pid && $0.isOnScreen
            }) else { throw missing }
            filter = SCContentFilter(desktopIndependentWindow: window)
            frame = Self.appKitFrame(window.frame)
            scale = CGFloat(filter.pointPixelScale)
            configuration.ignoreShadowsSingleWindow = true
        case .application:
            guard let choice, let app = content.applications.first(where: { $0.processID == choice.pid }),
                  content.windows.contains(where: { $0.owningApplication?.processID == choice.pid && $0.frame.intersects(display.frame) }) else {
                throw missing
            }
            filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
            filter.includeMenuBar = false
        case .display, .area:
            let excluded = content.applications.filter {
                $0.processID == ProcessInfo.processInfo.processIdentifier ||
                (clean && ["com.apple.notificationcenterui", "com.apple.finder"].contains($0.bundleIdentifier.lowercased()))
            }
            let visibleFinder = content.windows.filter {
                clean && $0.owningApplication?.bundleIdentifier.lowercased() == "com.apple.finder" && $0.windowLayer == 0
            }
            filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: visibleFinder)
            if mode == .area {
                guard let area, area.width >= 32, area.height >= 32,
                      CGRect(origin: .zero, size: screen.frame.size).contains(area) else { throw missing }
                configuration.sourceRect = area
                frame = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY,
                               width: area.width, height: area.height)
            }
        }
        configuration.width = max(2, Int((frame.width * scale).rounded()) & ~1)
        configuration.height = max(2, Int((frame.height * scale).rounded()) & ~1)
        return CaptureSource(frame: frame, filter: filter, configuration: configuration)
    }

    @MainActor
    static func appKitFrame(_ window: CGRect) -> CGRect {
        CGRect(x: window.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - window.maxY,
               width: window.width, height: window.height)
    }
}

struct CaptureSource {
    let frame: CGRect
    let filter: SCContentFilter
    let configuration: SCStreamConfiguration
}

@MainActor
final class AreaPicker {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
    private var panel: NSPanel?
    private var completion: ((CGRect?) -> Void)?

    func show(on screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        self.completion = completion
        let panel = Panel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.setFrame(screen.frame, display: true)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .screenSaver
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: RegionSelection { [weak self] region in self?.finish(region) })
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func finish(_ area: CGRect?) {
        panel?.orderOut(nil)
        panel = nil
        let callback = completion
        completion = nil
        callback?(area)
    }
}

private struct RegionSelection: View {
    let finish: (CGRect?) -> Void
    @State private var region: CGRect = .zero

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            ZStack {
                Path { path in path.addRect(bounds); path.addRect(region) }
                    .fill(.black.opacity(0.48), style: FillStyle(eoFill: true))
                Rectangle().stroke(.white, lineWidth: 2)
                    .frame(width: region.width, height: region.height).position(x: region.midX, y: region.midY)
                VStack {
                    HStack {
                        Text("Drag to select an area")
                        if region.width > 0 { Text("\(Int(region.width)) × \(Int(region.height))").monospacedDigit() }
                        Button("Cancel") { finish(nil) }.keyboardShortcut(.cancelAction)
                    }
                    .padding(14).background(.regularMaterial, in: Capsule())
                    Spacer()
                }.padding(.top, 60)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3).onChanged { value in
                region = CGRect(x: value.startLocation.x, y: value.startLocation.y, width: value.translation.width,
                                height: value.translation.height).standardized.integral.intersection(bounds)
            }.onEnded { _ in
                if region.width >= 32 && region.height >= 32 { finish(region) }
            })
        }.ignoresSafeArea()
    }
}
