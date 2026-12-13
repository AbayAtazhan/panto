import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ScreenCaptureKit

@MainActor
final class AppState: ObservableObject {
    struct Display: Identifiable, Hashable {
        let id: CGDirectDisplayID
        let name: String
        let pixelWidth: Int
        let pixelHeight: Int
        let supportsNotch: Bool
    }

    enum Phase: Equatable {
        case idle, opening, starting, recording(Date), finishing
    }

    let settings: AppSettings
    @Published private(set) var displays: [Display] = []
    @Published private(set) var phase = Phase.idle
    @Published private(set) var lastURL: URL?
    @Published private(set) var hasScreenPermission = false
    @Published private(set) var microphoneDenied = false
    @Published var message: String?
    @Published var editor: EditorModel?
    let zoomCounter = ZoomCounter()
    @Published var target = CaptureTarget() {
        didSet { if target.clean != oldValue.clean { settings.clean = target.clean } }
    }
    @Published var choices: [CaptureChoice] = []
    @Published var preview: CGImage?
    @Published var showingPreview = false
    @Published var webcam = false
    @Published var countdown = 0
    @Published var paused = false
    @Published var selectingArea = false
    @Published private(set) var recent = UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []
    private var editorWindow: EditorWindow?
    private let areaPicker = AreaPicker()
    private var didRestore = false
    private var startedCountdown = false
    private let recorder = Recorder()
    private let hud = HUDController()
    private let notchHUD = NotchHUDController()
    private var recordingDisplay: Display?
    var reopen: (() -> Void)?

    var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }
    var isBusy: Bool { phase == .starting || phase == .finishing || phase == .opening }
    var canStart: Bool { canOpen && selectedDisplay != nil && (target.ready || !hasScreenPermission) }

    init(settings: AppSettings) {
        self.settings = settings
        target = CaptureTarget(clean: settings.clean)
        refreshEnvironment()
        zoomCounter.togglePause = { [weak self] in self?.togglePause() }
        recorder.onLevel = { [weak self] level in
            guard let self, self.isRecording, !self.paused else { return }
            self.zoomCounter.level = level
        }
        recorder.onInterruption = { [weak self] message in self?.stop(reason: message) }
    }

    func refreshEnvironment() {
        hasScreenPermission = CGPreflightScreenCaptureAccess()
        let authorization = AVCaptureDevice.authorizationStatus(for: .audio)
        microphoneDenied = authorization == .denied || authorization == .restricted
        refreshDisplays()
    }

    func refreshDisplays() {
        displays = NSScreen.screens.compactMap { screen in
            guard let id = screen.pantoDisplayID else { return nil }
            return Display(id: id, name: screen.localizedName, pixelWidth: screen.pantoWidth,
                           pixelHeight: screen.pantoHeight, supportsNotch: NotchHUDController.notchFrame(for: screen) != nil)
        }
        if let recordingDisplay, !displays.contains(recordingDisplay) {
            stop(reason: String(localized: "The recorded display changed. Panto stopped recording."))
        }
        if phase == .idle, !displays.isEmpty, selectedDisplay == nil {
            settings.selectedDisplayID = displays.first?.id
        }
    }

    var selectedDisplay: Display? {
        displays.first { $0.id == settings.selectedDisplayID }
    }

    var controls: AppSettings.Controls {
        settings.controls == .notch && selectedDisplay?.supportsNotch != true ? .floating : settings.controls
    }

    func updateSources() async {
        preview = nil
        choices = []
        guard let id = selectedDisplay?.id, hasScreenPermission, phase == .idle,
              target.mode == .window || target.mode == .application else { return }
        do {
            let mode = target.mode
            let list = try await CaptureTarget.list(mode: mode, displayID: id)
            guard !Task.isCancelled, mode == target.mode, id == selectedDisplay?.id else { return }
            choices = list
            if let choice = target.choice {
                target.choice = list.first { $0.id == choice.id }
                if target.choice == nil { showingPreview = false }
            }
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }

    func updatePreview() async {
        preview = nil
        guard let id = selectedDisplay?.id, target.ready, hasScreenPermission, showingPreview, canOpen else { return }
        do {
            let source = try await target.resolve(displayID: id)
            let config = source.configuration
            let ratio = min(1, 760.0 / Double(max(config.width, config.height)))
            config.width = max(2, Int(Double(config.width) * ratio))
            config.height = max(2, Int(Double(config.height) * ratio))
            config.scalesToFit = true
            config.showsCursor = false
            while !Task.isCancelled, showingPreview, canOpen {
                let image = try await SCScreenshotManager.captureImage(contentFilter: source.filter, configuration: config)
                guard !Task.isCancelled, showingPreview, canOpen else { break }
                preview = image
                try await Task.sleep(for: .milliseconds(700))
            }
        } catch {
            if !Task.isCancelled { showingPreview = false; message = error.localizedDescription }
        }
    }

    func chooseArea() {
        guard let screen = NSScreen.screens.first(where: { $0.pantoDisplayID == selectedDisplay?.id }) else { return }
        showingPreview = false
        selectingArea = true
        hideWindow()
        areaPicker.show(on: screen) { [weak self] rect in
            guard let self else { return }
            if let rect { self.target.area = rect }
            self.selectingArea = false
            self.showWindow()
        }
    }

    func togglePause() {
        guard isRecording else { return }
        paused.toggle()
        recorder.setPaused(paused)
        if paused {
            zoomCounter.paused = Date()
            zoomCounter.level = 0
        } else if let date = zoomCounter.paused {
            zoomCounter.excluded += Date().timeIntervalSince(date)
            zoomCounter.paused = nil
        }
    }

    func toggle() {
        if countdown > 0 {
            startedCountdown = false
            countdown = 0
            return
        }
        if isRecording { stop() } else { start() }
    }

    private func start() {
        guard canStart, let display = selectedDisplay else { return }
        message = nil
        if !hasScreenPermission || !CGPreflightScreenCaptureAccess() {
            hasScreenPermission = CGRequestScreenCaptureAccess()
            showWindow()
            if !hasScreenPermission { openPrivacy("ScreenCapture") }
            return
        }
        hasScreenPermission = true
        showingPreview = false
        preview = nil
        phase = .starting
        let options = Recorder.Options(displayID: display.id, systemAudio: settings.systemAudio,
                                       microphone: settings.microphone, trigger: settings.trigger, target: target, webcam: webcam, editable: settings.editable)
        Task {
            if options.microphone, !(await AVCaptureDevice.requestAccess(for: .audio)) {
                microphoneDenied = true
                return fail(String(localized: "Allow microphone access or turn off Microphone to record without narration."))
            }
            if options.webcam, !(await AVCaptureDevice.requestAccess(for: .video)) {
                return fail(Webcam.failure.localizedDescription)
            }
            if settings.countdownEnabled {
                startedCountdown = true
                for number in (1...3).reversed() {
                    countdown = number
                    try? await Task.sleep(for: .seconds(1))
                    guard startedCountdown else { phase = .idle; return }
                }
                countdown = 0
                startedCountdown = false
            }
            if options.trigger != .clicks {
                HotKeyCenter.shared.onPress = { [weak self] in self?.manualZoom() }
                guard HotKeyCenter.shared.register(settings.hotKey) else {
                    return fail(String(localized: "The zoom shortcut is unavailable. Choose a different shortcut."))
                }
            }
            do {
                try await recorder.start(options: options)
                let now = Date()
                phase = .recording(now)
                recordingDisplay = display
                zoomCounter.count = 0
                zoomCounter.level = 0
                zoomCounter.excluded = 0
                zoomCounter.paused = nil
                paused = false
                hideWindow()
                let zoom: () -> Void = { [weak self] in self?.manualZoom() }
                let stop: () -> Void = { [weak self] in self?.stop() }
                switch controls {
                case .notch:
                    notchHUD.show(counter: zoomCounter, startedAt: now, onZoom: zoom, onStop: stop)
                case .floating:
                    let screen = NSScreen.screens.first { $0.pantoDisplayID == display.id }
                    hud.show(counter: zoomCounter, startedAt: now, on: screen, onZoom: zoom, onStop: stop)
                case .menu:
                    break
                }
                refreshDisplays()
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func fail(_ reason: String) {
        HotKeyCenter.shared.unregister()
        phase = .idle
        refreshEnvironment()
        message = reason
        showWindow()
    }

    func manualZoom() {
        guard isRecording else { return }
        guard !paused else { return }
        if recorder.addManualZoom() { zoomCounter.count += 1 }
        else { NSSound.beep() }
    }

    func stop(reason: String? = nil) {
        guard isRecording else { return }
        phase = .finishing
        paused = false
        recordingDisplay = nil
        HotKeyCenter.shared.unregister()
        hud.hide()
        notchHUD.hide()
        showWindow()
        Task {
            do {
                let result = try await recorder.stop()
                phase = .idle
                refreshEnvironment()
                var notice = reason
                if webcam && result.metadata.cameraFile == nil { notice = String(localized: "No camera frames received.") }
                if settings.microphone && !result.hasMicrophone { notice = String(localized: "No microphone audio received.") }
                edit(result, notice: notice)
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    var canOpen: Bool { phase == .idle && editor == nil && !selectingArea }

    func openRecording() {
        guard canOpen else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie]
        panel.directoryURL = FileManager.default.pantoRecordingsDirectory
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else {
            phase = .idle
            return
        }
        open(url)
    }

    func recover() {
        guard !didRestore else { return }
        didRestore = true
        if let path = UserDefaults.standard.string(forKey: "activeProject") {
            UserDefaults.standard.removeObject(forKey: "activeProject")
            if FileManager.default.fileExists(atPath: path) { open(URL(fileURLWithPath: path)) }
        }
    }

    func open(_ url: URL) {
        guard canOpen else { return }
        showingPreview = false
        phase = .opening
        Task {
            do {
                let saved = try await ProjectStore.shared.loadAsync(url)
                let asset = AVURLAsset(url: url)
                guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                    throw RendererError.noVideoTrack
                }
                let duration = try await track.load(.timeRange).duration.seconds
                let size = try await track.load(.naturalSize)
                let transform = try await track.load(.preferredTransform)
                let frame = CGRect(origin: .zero, size: size).applying(transform)
                guard duration.isFinite, duration > 0, !frame.isEmpty else { throw RendererError.noVideoTrack }
                let audio = try await asset.loadTracks(withMediaType: .audio)
                let result = Recorder.Result(url: url, shots: [], duration: duration, hasSystemAudio: !audio.isEmpty,
                                             hasMicrophone: false, width: Int(frame.width), height: Int(frame.height))
                phase = .idle
                edit(result, notice: nil, saved: saved)
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func edit(_ result: Recorder.Result, notice: String?,
                      saved: (ProjectStore.Document, RecordingMetadata)? = nil) {
        lastURL = result.url
        recent.removeAll { $0 == result.url.path }
        recent.insert(result.url.path, at: 0)
        recent = Array(recent.prefix(15))
        UserDefaults.standard.set(recent, forKey: "recentProjects")
        UserDefaults.standard.set(result.url.path, forKey: "activeProject")
        let model = EditorModel(result: result, zoom: settings.zoom, store: .shared, saved: saved)
        if let notice { model.status = notice }
        model.onExported = { [weak self] url in
            self?.lastURL = url
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        model.onClose = { [weak self] in
            guard let self else { return }
            self.editorWindow?.window.orderOut(nil)
            self.editorWindow = nil
            self.editor = nil
            UserDefaults.standard.removeObject(forKey: "activeProject")
            self.showWindow()
        }
        editor = model
        editorWindow = EditorWindow(model: model)
        editorWindow?.window.makeKeyAndOrderFront(nil)
        hideWindow()
    }

    func forgetRecent(_ path: String) {
        recent.removeAll { $0 == path }
        UserDefaults.standard.set(recent, forKey: "recentProjects")
    }

    func revealLast() {
        guard let lastURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([lastURL])
    }

    func openRecordingsFolder() {
        let directory = FileManager.default.pantoRecordingsDirectory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(directory) { message = String(localized: "Could not open the recordings folder.") }
        } catch { message = error.localizedDescription }
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let editorWindow { editorWindow.window.makeKeyAndOrderFront(nil); return }
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "recorder" }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            reopen?()
        }
    }

    private func hideWindow() {
        NSApp.windows.first { $0.identifier?.rawValue == "recorder" }?.orderOut(nil)
    }

    func openPrivacy(_ service: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(service)") {
            NSWorkspace.shared.open(url)
        }
    }
}
