import AVFoundation
import SwiftUI

@MainActor
final class EditorModel: ObservableObject, Identifiable {
    let id = UUID()
    let input: URL
    let duration: Double
    let size: CGSize
    let player: AVPlayer
    let metadata: RecordingMetadata
    let audioTrackCount: Int
    let store: ProjectStore?
    @Published var plan: EditPlan { didSet { scheduleSave() } }
    var shots: [ZoomShot] { plan.shots }
    var zoom: Double {
        get { plan.zoom }
        set { plan.zoom = newValue }
    }
    var cuts: CutList { CutList(duration: duration, cuts: plan.cuts) }
    var playbackDuration: Double { previewing ? cuts.length : duration }
    var sourceTime: Double { previewing ? cuts.sourceTime(currentTime) : currentTime }
    @Published var selected: Int?
    @Published var mark: Double?
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isExporting = false
    @Published private(set) var progress = 0.0
    @Published private(set) var previewing = false
    @Published private(set) var preparing = false
    @Published private(set) var saveError: String?
    @Published private(set) var saving = false
    @Published var status: String
    @Published private var undoStack: [EditPlan] = []
    @Published private var redoStack: [EditPlan] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canEdit: Bool { !isExporting && !previewing && !preparing }

    var onExported: ((URL) -> Void)?
    var onClose: (() -> Void)?
    private var observer: Any?
    private var endObserver: Any?
    private var exportTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var writeMotion = false
    @Published var transcribing = false

    func transcribe(language: String, trackIndex: Int) {
        guard canEdit else { return }
        pause()
        preparing = true
        transcribing = true
        progress = 0
        previewTask = Task {
            defer { preparing = false; transcribing = false }
            do {
                let captions = try await Captioning.generate(source: input, language: language, trackIndex: trackIndex) { [weak self] value in
                    self?.progress = value
                }
                try Task.checkCancellation()
                checkpoint()
                plan.captions = captions
                plan.captionsVisible = true
            } catch {
                if !Task.isCancelled { status = error.localizedDescription }
            }
        }
    }

    func cancelPreparation() { previewTask?.cancel() }

    init(result: Recorder.Result, zoom: Double, store: ProjectStore? = nil,
         saved: (ProjectStore.Document, RecordingMetadata)? = nil) {
        input = result.url
        audioTrackCount = result.audioTrackCount ?? ((result.hasSystemAudio ? 1 : 0) + (result.hasMicrophone ? 1 : 0))
        self.store = store
        duration = max(result.duration, 1.0 / 60)
        size = CGSize(width: result.width, height: result.height)
        plan = saved?.0.edits ?? EditPlan(shots: result.shots, zoom: zoom)
        metadata = saved?.1 ?? result.metadata
        writeMotion = saved == nil && (!metadata.path.isEmpty || metadata.cameraFile != nil)
        player = AVPlayer(url: result.url)
        status = result.url.lastPathComponent
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, note.object as? AVPlayerItem === self.player.currentItem else { return }
                self.pause()
                self.currentTime = self.playbackDuration
            }
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, time.isNumeric else { return }
                self.currentTime = max(0, min(time.seconds, self.playbackDuration))
            }
        }
        if let saved { seek(toFraction: saved.0.position / duration) }
        else { save() }
    }

    deinit {
        if let observer { player.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    private func scheduleSave() {
        guard store != nil else { return }
        saving = true
        autosave?.cancel()
        autosave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            self?.save()
        }
    }

    @discardableResult
    func save() -> Bool {
        autosave?.cancel()
        guard let store else { return true }
        defer { saving = false }
        do {
            try store.save(source: input, edits: plan, position: sourceTime, metadata: writeMotion ? metadata : nil)
            writeMotion = false
            saveError = nil
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func close() {
        guard !isExporting else { return }
        pause()
        previewTask?.cancel()
        if save() { onClose?() }
    }

    func togglePlay() {
        if isPlaying { pause(); return }
        if currentTime >= playbackDuration - 0.02 { seek(toFraction: 0) }
        player.play()
        isPlaying = true
    }

    func seek(toFraction value: Double) {
        let time = min(max(value, 0), 1) * playbackDuration
        player.seek(to: CMTime(seconds: time, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = time
    }

    func seekSource(_ time: Double) {
        seek(toFraction: previewing ? cuts.outputTime(time) / cuts.length : time / duration)
    }

    func togglePreview() {
        guard !preparing, !isExporting else { return }
        pause()
        let time = sourceTime
        if previewing {
            player.replaceCurrentItem(with: AVPlayerItem(url: input))
            previewing = false
            seekSource(time)
            return
        }
        preparing = true
        previewTask = Task {
            defer { preparing = false }
            do {
                let movie = try await Renderer.prepare(input: input, plan: plan, metadata: metadata)
                try Task.checkCancellation()
                player.replaceCurrentItem(with: movie.playerItem())
                previewing = true
                seekSource(time)
            } catch {
                if !Task.isCancelled { status = error.localizedDescription }
            }
        }
    }

    func checkpoint() {
        if undoStack.count >= 64 { undoStack.removeFirst() }
        undoStack.append(plan)
        redoStack.removeAll()
    }

    func undo() {
        guard canEdit, let previous = undoStack.popLast() else { return }
        redoStack.append(plan)
        plan = previous
        selected = nil
        mark = nil
    }

    func redo() {
        guard canEdit, let next = redoStack.popLast() else { return }
        undoStack.append(plan)
        plan = next
        selected = nil
        mark = nil
    }

    func removeRange(_ start: Double, _ end: Double) {
        guard canEdit else { return }
        let span = Span(start: min(start, end), end: max(start, end))
        guard span.length > 0.01 else { return }
        let updated = CutList(duration: duration, cuts: plan.cuts + [span])
        guard updated.length >= 0.1, updated.length < cuts.length else {
            status = String(localized: "Keep at least 0.1 seconds of video.")
            return
        }
        checkpoint()
        plan.cuts.append(span)
        mark = nil
    }

    func addShot(at point: CGPoint) {
        guard canEdit else { return }
        pause()
        checkpoint()
        let start = max(0, currentTime - 0.15)
        let shot = ZoomShot(start: start, end: min(duration, start + 1.7),
                            x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        plan.shots.append(shot)
        plan.shots.sort { $0.start < $1.start }
        selected = shots.lastIndex(of: shot)
    }

    func deleteSelected() {
        guard canEdit, let selected, shots.indices.contains(selected) else { return }
        checkpoint()
        plan.shots.remove(at: selected)
        self.selected = nil
    }

    func select(_ index: Int) {
        guard shots.indices.contains(index) else { return }
        pause()
        selected = index
        seekSource(shots[index].start)
    }

    func moveShot(_ index: Int, to start: Double) {
        guard canEdit, shots.indices.contains(index) else { return }
        let length = shots[index].end - shots[index].start
        let newStart = min(max(start, 0), max(0, duration - length))
        plan.shots[index].start = newStart
        plan.shots[index].end = min(duration, newStart + length)
        selected = index
    }

    func export() {
        guard !isExporting, !preparing, save() else { return }
        pause()
        isExporting = true
        progress = 0
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Exporting a video")
        exportTask = Task {
            defer {
                ProcessInfo.processInfo.endActivity(activity)
                isExporting = false
                exportTask = nil
            }
            do {
                let output = try await Renderer.render(input: input, plan: plan, metadata: metadata) { [weak self] in
                    self?.progress = $0
                }
                onExported?(output)
            } catch {
                status = Task.isCancelled ? String(localized: "Export cancelled") : error.localizedDescription
            }
        }
    }

    func cancelExport() { exportTask?.cancel() }

    func timecode(_ value: Double) -> String {
        let total = Int(max(0, value))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
