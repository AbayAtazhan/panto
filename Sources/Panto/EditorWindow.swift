import SwiftUI

@MainActor
final class EditorWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let model: EditorModel

    init(model: EditorModel) {
        self.model = model
        let available = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let size = CGSize(width: min(1160, available.width - 48), height: min(790, available.height - 60))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = model.input.lastPathComponent
        window.representedURL = model.input
        window.contentMinSize = NSSize(width: 820, height: 490)
        let hosting = NSHostingView(rootView: EditorView(model: model))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.center()
        window.setFrameAutosaveName("PantoEditor")
        window.delegate = self
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !model.isExporting else { NSSound.beep(); return false }
        return model.save()
    }

    func windowWillClose(_ notification: Notification) { model.close() }
}
