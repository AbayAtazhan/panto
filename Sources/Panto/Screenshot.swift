import AppKit
import SwiftUI

/// Renders the main window into a PNG without Screen Recording permission
/// (it captures the app's own view hierarchy, not the display).
enum Screenshot {
    @MainActor
    static func capture(to url: URL, icon: URL?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if let icon, let image = NSImage(contentsOf: icon) {
            app.applicationIconImage = image
        }

        let suite = "panto.screenshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let state = AppState(settings: settings)
        state.refreshEnvironment()

        let root = ContentView()
            .environmentObject(state)
            .environmentObject(settings)
            .environment(\.controlActiveState, .key)
        let hosting = NSHostingView(rootView: root)
        let fitting = hosting.fittingSize
        let size = fitting
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            window.appearance = NSAppearance(named: style == "Light" ? .aqua : .darkAqua)
        }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.orderFront(nil)

        RunLoop.main.run(until: Date().addingTimeInterval(0.8))

        guard let view = window.contentView,
              let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return
        }
        view.cacheDisplay(in: view.bounds, to: representation)
        if let data = representation.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.orderOut(nil)
    }
}
