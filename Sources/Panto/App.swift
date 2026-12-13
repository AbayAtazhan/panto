import AppKit
import SwiftUI

struct PantoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState(settings: AppSettings())
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Panto", id: "recorder") {
            ContentView()
                .environmentObject(state)
                .environmentObject(state.settings)
                .onAppear {
                    appDelegate.state = state
                    UpdateController.shared.canNotify = { [weak state] in state?.canOpen == true }
                    let open = openWindow
                    state.reopen = { open(id: "recorder") }
                    state.refreshEnvironment()
                    state.recover()
                }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) { UpdateCommands() }
            CommandGroup(replacing: .newItem) {
                Button("Open Recording…", action: state.openRecording)
                    .keyboardShortcut("o")
                    .disabled(!state.canOpen)
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(state)
        } label: {
            Image(systemName: state.isRecording ? "stop.circle.fill" : "record.circle")
                .accessibilityLabel("Panto")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        UpdateController.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { state?.showWindow() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let state else { return .terminateNow }
        guard state.phase != .idle || state.editor != nil else { return .terminateNow }
        state.showWindow()
        let alert = NSAlert()
        if state.isRecording {
            alert.messageText = String(localized: "Stop recording before quitting?")
            alert.informativeText = String(localized: "Stop to save the original and review your zooms.")
            alert.addButton(withTitle: String(localized: "Keep Recording"))
            alert.addButton(withTitle: String(localized: "Stop and Edit"))
            if alert.runModal() == .alertSecondButtonReturn { state.stop() }
        } else if let editor = state.editor, !editor.isExporting {
            if editor.save() {
                UserDefaults.standard.removeObject(forKey: "activeProject")
                return .terminateNow
            }
        } else {
            NSSound.beep()
        }
        return .terminateCancel
    }
}
