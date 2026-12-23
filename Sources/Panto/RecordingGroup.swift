import AppKit

/// Each display owns its stream and file. Narration is captured only once.
@MainActor
final class RecordingGroup {
    var onLevel: (@MainActor (Double) -> Void)?
    var onInterruption: ((String) -> Void)?
    private var sessions: [Recorder] = []
    private var starting = false
    private var startupFailure: String?
    // Without this an idle display can sleep mid-recording, and App Nap can slow
    // pointer sampling when the controls are only in the menu bar.
    private var activity: NSObjectProtocol?

    static func configurations(primary: Recorder.Options, additional: [CGDirectDisplayID]) -> [Recorder.Options] {
        guard primary.target.mode == .display, !additional.isEmpty else { return [primary] }
        var seen = Set([primary.displayID])
        let ids = [primary.displayID] + additional.filter { seen.insert($0).inserted }
        return ids.enumerated().map { index, id in
            var options = primary
            options.displayID = id
            options.displayNumber = index + 1
            if index > 0 {
                options.webcam = false
                options.microphone = false
                options.systemAudio = false
            }
            return options
        }
    }

    func start(options: Recorder.Options, additional: [CGDirectDisplayID]) async throws {
        starting = true
        startupFailure = nil
        endActivity()
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled],
                                                         reason: "Recording the screen")
        defer { starting = false }
        let configs = Self.configurations(primary: options, additional: additional)
        sessions = configs.map { _ in Recorder() }
        let jobs = zip(sessions, configs).map { session, config in
            session.onLevel = onLevel
            session.onInterruption = { [weak self] reason in
                guard let self else { return }
                if self.starting { self.startupFailure = reason }
                else { self.onInterruption?(reason) }
            }
            return Task { try await session.start(options: config) }
        }
        var failure: Error?
        for job in jobs {
            if case .failure(let error) = await job.result { failure = error }
        }
        let urls = sessions.compactMap { $0.currentURL?.path }
        if !urls.isEmpty { UserDefaults.standard.set(urls, forKey: "unfinishedRecordings") }
        if let error = failure ?? startupFailure.map({ Recorder.RecorderError.captureFailed($0) }) {
            _ = await stop()
            throw error
        }
    }

    func setPaused(_ value: Bool) {
        let time = CACurrentMediaTime()
        for session in sessions { session.setPaused(value, at: time) }
    }

    func addManualZoom() -> Bool {
        let point = NSEvent.mouseLocation
        let active = sessions.first { $0.contains(point) } ?? sessions.first
        return active?.addManualZoom() ?? false
    }

    func stop() async -> [Result<Recorder.Result, Error>] {
        let end = CACurrentMediaTime()
        let jobs = sessions.map { session in Task { try await session.stop(at: end) } }
        sessions = []
        var results: [Result<Recorder.Result, Error>] = []
        for job in jobs { results.append(await job.result) }
        endActivity()
        return results
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }
}
