import AVFoundation
import AppKit
import ScreenCaptureKit

@MainActor
final class Recorder {
    struct Options {
        var displayID: CGDirectDisplayID
        var systemAudio: Bool
        var microphone: Bool
        var trigger: TriggerMode
        var target = CaptureTarget()
        var webcam = false
        var editable = true
        var gain = 1.0
        var displayNumber: Int?
    }

    struct Result {
        let url: URL
        let shots: [ZoomShot]
        let duration: Double
        let hasSystemAudio: Bool
        let hasMicrophone: Bool
        let width: Int
        let height: Int
        var metadata = RecordingMetadata()
        var audioTrackCount: Int?
    }

    enum RecorderError: LocalizedError {
        case noDisplay
        case noStream
        case writerFailed(String)
        case captureFailed(String)

        var errorDescription: String? {
            switch self {
            case .noDisplay: return String(localized: "No display available to capture.")
            case .noStream: return String(localized: "Recorder is not running.")
            case .writerFailed(let message): return String(format: String(localized: "Could not write the video: %@"), message)
            case .captureFailed(let message): return String(format: String(localized: "Screen capture failed: %@"), message)
            }
        }
    }

    private(set) var currentURL: URL?
    private var stream: SCStream?
    private var output: CaptureOutput?
    private var tracker: ClickTracker?
    private var manualEvents: [RawClick] = []
    private var webcam: Webcam?
    private var automatic = false
    var onLevel: (@MainActor (Double) -> Void)?
    private var interruption: String?
    var onInterruption: ((String) -> Void)?

    func start(options: Options) async throws {
        guard stream == nil else { throw RecorderError.captureFailed("Already recording.") }
        let source = try await options.target.resolve(displayID: options.displayID)
        let filter = source.filter
        let configuration = source.configuration
        automatic = options.trigger != .hotkey
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.queueDepth = 5
        configuration.showsCursor = !options.editable
        configuration.scalesToFit = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.captureResolution = .best
        configuration.capturesAudio = options.systemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.captureMicrophone = options.microphone
        if options.microphone {
            guard let mic = AVCaptureDevice.default(for: .audio) else {
                throw RecorderError.captureFailed(String(localized: "No microphone found. Connect one or turn off Microphone."))
            }
            configuration.microphoneCaptureDeviceID = mic.uniqueID
        }

        let directory = FileManager.default.pantoRecordingsDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suffix = options.displayNumber.map { " — \($0)" } ?? ""
        let url = FileManager.default.availableURL(directory.appendingPathComponent("Panto \(Self.timestamp())\(suffix).mov"))
        let output = try CaptureOutput(url: url, configuration: configuration, filter: filter)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
        interruption = nil
        output.onFailure = { [weak self, weak output] message in
            guard let self, let output, self.output === output, self.interruption == nil else { return }
            self.interruption = message
            self.onInterruption?(message)
        }
        output.onLevel = onLevel
        output.gain = options.gain
        self.output = output
        self.stream = stream
        do {
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
            if options.systemAudio {
                try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
            }
            if options.microphone {
                try stream.addStreamOutput(output, type: .microphone, sampleHandlerQueue: output.queue)
            }
            if options.webcam {
                let camera = try Webcam(source: url, capture: output)
                webcam = camera
                try await camera.start()
            }
            try await stream.startCapture()
            if let interruption {
                try? await stream.stopCapture()
                throw RecorderError.captureFailed(interruption)
            }
        } catch {
            self.stream = nil
            self.output = nil
            await webcam?.stop()
            output.queue.sync { webcam?.cancel() }
            webcam = nil
            output.cancel()
            throw RecorderError.captureFailed(error.localizedDescription)
        }

        currentURL = url
        output.checkForFirstFrame()
        manualEvents = []
        let tracker = ClickTracker(screenFrame: source.frame, windowID: options.target.choice?.windowID, editable: options.editable)
        tracker.start()
        self.tracker = tracker
    }

    func setPaused(_ paused: Bool, at now: Double) {
        tracker?.setPaused(paused, at: now)
        output?.setPaused(paused, at: now)
    }

    func contains(_ point: CGPoint) -> Bool { tracker?.frame.contains(point) == true }

    func addManualZoom() -> Bool {
        guard stream != nil, let click = tracker?.manual() else { return false }
        manualEvents.append(click)
        return true
    }

    func stop(at endHost: Double) async throws -> Result {
        guard let stream, let output else { throw RecorderError.noStream }
        currentURL = nil
        self.stream = nil
        self.output = nil
        tracker?.stop()
        let events = automatic ? (tracker?.events ?? []) : []
        let path = tracker?.samples ?? []
        tracker = nil
        try? await stream.stopCapture()
        await webcam?.stop()
        let camera = webcam
        webcam = nil
        do {
            var result = try await output.finish(at: endHost, clicks: events, manual: manualEvents, path: path)
            if let camera, let info = await camera.finish(start: output.origin) {
                result.metadata.cameraFile = info.0
                result.metadata.cameraOffset = info.1
            }
            return result
        } catch {
            camera?.cancel()
            throw error
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter.string(from: Date())
    }
}

extension NSScreen {
    var pantoDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

extension FileManager {
    var pantoRecordingsDirectory: URL {
        let base = urls(for: .moviesDirectory, in: .userDomainMask).first ?? homeDirectoryForCurrentUser
        return base.appendingPathComponent("Panto", isDirectory: true)
    }
}

extension NSScreen {
    var pantoWidth: Int { max(2, Int((frame.width * backingScaleFactor).rounded()) & ~1) }
    var pantoHeight: Int { max(2, Int((frame.height * backingScaleFactor).rounded()) & ~1) }
}

extension FileManager {
    func availableURL(_ requested: URL) -> URL {
        var candidate = requested
        var number = 2
        while fileExists(atPath: candidate.path) {
            let base = requested.deletingPathExtension().lastPathComponent
            candidate = requested.deletingLastPathComponent()
                .appendingPathComponent("\(base) \(number).\(requested.pathExtension)")
            number += 1
        }
        return candidate
    }
}

/// A separate writer for each recording. All three outputs and the finish barrier
/// run on the same serial queue, including callbacks arriving after stopCapture.
final class CaptureOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    typealias RecorderError = Recorder.RecorderError
    let queue = DispatchQueue(label: "app.panto.writer", qos: .userInitiated)
    var onFailure: (@MainActor (String) -> Void)?
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let mic: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width: Int
    private let height: Int
    private var closed = false
    private var clock = CaptureClock()
    var gain = 1.0
    private var lastLevel = 0.0
    private let resumeFilter: SCContentFilter?
    private let resumeConfig: SCStreamConfiguration
    private var heartbeat: DispatchSourceTimer?
    private var awaitingRefresh = false
    var onLevel: (@MainActor (Double) -> Void)?
    var origin: Double { firstPTS?.seconds ?? 0 }

    var readyForTestFrame: Bool { queue.sync { writer.status == .writing && video.isReadyForMoreMediaData } }

    func setPaused(_ value: Bool, at time: Double) {
        queue.async { [self] in
            guard !closed else { return }
            clock.setPaused(value, at: time)
            guard !value, let filter = resumeFilter else { return }
            // A static window may not emit a complete frame after a pause.
            // Request the current picture using the original capture filter only.
            awaitingRefresh = true
            SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: resumeConfig) { [weak self] sample, _ in
                guard let self, let sample, sample.isValid else { return }
                self.queue.async {
                    guard !self.closed, self.awaitingRefresh, self.clock.timestamp(time) != nil,
                          let frame = sample.imageBuffer,
                          CVPixelBufferGetWidth(frame) == self.width, CVPixelBufferGetHeight(frame) == self.height else { return }
                    // Round upwards so timestamp conversion never puts a refresh inside the pause.
                    let tick = CMTime(value: Int64(ceil(time * 60000)), timescale: 60000)
                    self.appendFrame(frame, at: tick)
                }
            }
        }
    }

    func cameraTime(_ time: CMTime) -> CMTime? {
        guard !closed, let firstPTS, let pts = clock.timestamp(time.seconds), pts >= firstPTS.seconds else { return nil }
        return CMTime(seconds: pts, preferredTimescale: 60000)
    }

    func cameraFailed() {
        report(Webcam.failure.localizedDescription)
    }
    private var firstPTS: CMTime?
    private var lastPTS: CMTime?
    private var lastFrame: CVPixelBuffer?
    private var hasAudio = false
    private var hasMic = false

    init(url: URL, configuration: SCStreamConfiguration, filter: SCContentFilter? = nil) throws {
        resumeFilter = filter
        let image = SCStreamConfiguration()
        image.width = configuration.width
        image.height = configuration.height
        image.pixelFormat = kCVPixelFormatType_32BGRA
        image.showsCursor = configuration.showsCursor
        image.ignoreShadowsSingleWindow = configuration.ignoreShadowsSingleWindow
        image.scalesToFit = configuration.scalesToFit
        image.captureResolution = configuration.captureResolution
        if !configuration.sourceRect.isEmpty { image.sourceRect = configuration.sourceRect }
        resumeConfig = image
        width = configuration.width
        height = configuration.height
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Periodic movie fragments keep completed intervals readable after interruption.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        self.writer = writer
        let settings = Self.videoSettings(width: width, height: height)
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw RecorderError.writerFailed(String(localized: "Unsupported display resolution."))
        }
        video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(video) else { throw RecorderError.writerFailed(String(localized: "Cannot add video track.")) }
        writer.add(video)
        func makeAudio(channels: Int) throws -> AVAssetWriterInput {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: channels == 1 ? 128_000 : 192_000
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecorderError.writerFailed(String(localized: "Cannot add audio track.")) }
            writer.add(input)
            return input
        }
        audio = configuration.capturesAudio ? try makeAudio(channels: 2) : nil
        mic = configuration.captureMicrophone ? try makeAudio(channels: 1) : nil
        super.init()
        guard writer.startWriting() else { throw failure }
        if filter != nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in
                guard let self, !self.closed, !self.awaitingRefresh, let frame = self.lastFrame,
                      let last = self.lastPTS else { return }
                // Stay behind the capture latency. A heartbeat stamped "now" would reject
                // a real frame that was captured earlier but is still being delivered.
                let now = CACurrentMediaTime() - 0.25
                guard let t = self.clock.timestamp(now), t - last.seconds > 0.65 else { return }
                self.appendFrame(frame, at: CMTime(seconds: now, preferredTimescale: 60000))
            }
            heartbeat = timer
            timer.resume()
        }
    }

    private var failure: RecorderError {
        .writerFailed(writer.error?.localizedDescription ?? String(localized: "No usable video frames. Try recording again."))
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !closed, sample.isValid, sample.dataReadiness == .ready else { return }
        guard writer.status == .writing else { report(failure.localizedDescription); return }
        let pts = sample.presentationTimeStamp
        guard pts.isNumeric else { return }
        if type == .screen {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
                  let frame = sample.imageBuffer else { return }
            appendFrame(frame, at: pts)
        } else if type == .audio || type == .microphone {
            appendAudio(sample, microphone: type == .microphone)
        }
    }

    func appendFrame(_ frame: CVPixelBuffer, at raw: CMTime) {
        guard let mapped = clock.timestamp(raw.seconds) else { return }
        let pts = CMTime(seconds: mapped, preferredTimescale: 60000)
        dispatchPrecondition(condition: .onQueue(queue))
        guard !closed, lastPTS.map({ pts > $0 }) ?? true else { return }
        if firstPTS == nil {
            writer.startSession(atSourceTime: pts)
            firstPTS = pts
        }
        // Keep the newest picture even when the encoder is busy, so the heartbeat or
        // Stop can still write it if the screen does not change again.
        lastFrame = frame
        guard video.isReadyForMoreMediaData else { return }
        if adaptor.append(frame, withPresentationTime: pts) {
            lastPTS = pts
            awaitingRefresh = false
        } else {
            report(failure.localizedDescription)
        }
    }

    func appendAudio(_ sample: CMSampleBuffer, microphone: Bool) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let pts = cameraTime(sample.presentationTimeStamp),
              let input = microphone ? mic : audio, input.isReadyForMoreMediaData else { return }
        let sample = microphone && gain != 1 ? Self.amplify(sample, gain: gain) ?? sample : sample
        if microphone, pts.seconds - lastLevel > 0.08 {
            lastLevel = pts.seconds
            let level = Self.level(sample)
            DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
        }
        var timing = CMSampleTimingInfo(duration: sample.numSamples > 0 ? CMTimeMultiplyByRatio(sample.duration, multiplier: 1, divisor: Int32(sample.numSamples)) : .invalid,
                                        presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var shifted: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleBufferOut: &shifted) == noErr, let shifted, input.append(shifted) else {
            report(failure.localizedDescription)
            return
        }
        if microphone { hasMic = true } else { hasAudio = true }
    }

    // Never modify a shared ScreenCaptureKit buffer in place.
    static func amplify(_ input: CMSampleBuffer, gain: Double) -> CMSampleBuffer? {
        guard let desc = input.formatDescription, input.numSamples > 0 else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: desc)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(input.numSamples)) else { return nil }
        pcm.frameLength = pcm.frameCapacity
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(input, at: 0, frameCount: Int32(input.numSamples),
                                                          into: pcm.mutableAudioBufferList) == noErr else { return nil }
        let scale = min(2, max(0, gain))
        for buffer in UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList) {
            guard let raw = buffer.mData else { return nil }
            let n = Int(buffer.mNumberChannels) * Int(pcm.frameLength)
            switch format.commonFormat {
            case .pcmFormatFloat32:
                let p = raw.assumingMemoryBound(to: Float.self)
                for i in 0..<n { p[i] = min(1, max(-1, p[i] * Float(scale))) }
            case .pcmFormatInt16:
                let p = raw.assumingMemoryBound(to: Int16.self)
                for i in 0..<n { p[i] = Int16(clamping: Int(Double(p[i]) * scale)) }
            case .pcmFormatInt32:
                let p = raw.assumingMemoryBound(to: Int32.self)
                for i in 0..<n { p[i] = Int32(clamping: Int(Double(p[i]) * scale)) }
            default: return nil
            }
        }
        var output: CMSampleBuffer?
        guard CMAudioSampleBufferCreateWithPacketDescriptions(allocator: nil, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: desc, sampleCount: input.numSamples,
            presentationTimeStamp: input.presentationTimeStamp, packetDescriptions: nil, sampleBufferOut: &output) == noErr,
            let output else { return nil }
        do { try output.setDataBuffer(fromAudioBufferList: pcm.audioBufferList); return output }
        catch { return nil }
    }

    private static func level(_ sample: CMSampleBuffer) -> Double {
        guard let description = sample.formatDescription else { return 0 }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sample.numSamples)) else { return 0 }
        pcm.frameLength = pcm.frameCapacity
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(sample.numSamples),
                                                          into: pcm.mutableAudioBufferList) == noErr else { return 0 }
        var peak = 0.0
        for i in 0..<Int(pcm.frameLength) {
            if let data = pcm.floatChannelData { peak = max(peak, abs(Double(data[0][i]))) }
            else if let data = pcm.int16ChannelData { peak = max(peak, abs(Double(data[0][i])) / 32768) }
            else if let data = pcm.int32ChannelData { peak = max(peak, abs(Double(data[0][i])) / 2147483648) }
        }
        return min(1, sqrt(peak))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        report(error.localizedDescription)
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onFailure?(message) }
    }

    func checkForFirstFrame() {
        queue.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, !self.closed, self.lastPTS == nil, self.clock.pausedAt == nil else { return }
            self.report(self.failure.localizedDescription)
        }
    }

    func cancel() {
        queue.async {
            self.closed = true
            self.heartbeat?.cancel()
            if self.writer.status == .writing { self.writer.cancelWriting() }
        }
    }

    func finish(at endHost: Double, clicks: [RawClick], manual: [RawClick], path: [PointerSample] = []) async throws -> Recorder.Result {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                closed = true
                heartbeat?.cancel()
                guard writer.status == .writing, let firstPTS, let lastPTS, let lastFrame else {
                    if writer.status == .writing { writer.cancelWriting() }
                    continuation.resume(throwing: failure)
                    return
                }
                // ScreenCaptureKit can stop producing frames on a static desktop.
                // Hold the last complete frame until Stop, even with audio disabled.
                let step = CMTime(value: 1, timescale: 60)
                let end = max(lastPTS + step, CMTime(seconds: clock.end(endHost), preferredTimescale: 60_000))
                if end - lastPTS > step + step, video.isReadyForMoreMediaData {
                    _ = adaptor.append(lastFrame, withPresentationTime: end - step)
                }
                guard writer.status == .writing else {
                    continuation.resume(throwing: failure)
                    return
                }
                writer.endSession(atSourceTime: end)
                video.markAsFinished()
                audio?.markAsFinished()
                mic?.markAsFinished()
                let duration = (end - firstPTS).seconds
                let shots = ZoomMath.timeline(clicks: clicks, manual: manual, start: firstPTS.seconds, duration: duration)
                var relative = path.compactMap { point -> PointerSample? in
                    var point = point
                    point.t -= firstPTS.seconds
                    return point.t >= 0 && point.t <= duration ? point : nil
                }
                // An idle pointer can have just one observation before the first video frame.
                if let first = path.last(where: { $0.t < firstPTS.seconds }), first.visible {
                    relative.insert(PointerSample(t: 0, x: first.x, y: first.y), at: 0)
                }
                let result = Recorder.Result(url: writer.outputURL, shots: shots, duration: duration,
                                             hasSystemAudio: hasAudio, hasMicrophone: hasMic, width: width, height: height, metadata: RecordingMetadata(path: relative))
                writer.finishWriting { [self] in
                    if writer.status == .completed { continuation.resume(returning: result) }
                    else { continuation.resume(throwing: failure) }
                }
            }
        }
    }
    // MARK: - Quality

    private static func videoSettings(width: Int, height: Int) -> [String: Any] {
        let pixels = Double(width * height)
        // ~0.12 bits per pixel per frame: crisp text at 60 fps without silly file sizes.
        let bitrate = max(24_000_000, min(160_000_000, Int(pixels * 60 * 0.12)))
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: 120,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoAllowFrameReorderingKey: true
            ]
        ]
    }

}
