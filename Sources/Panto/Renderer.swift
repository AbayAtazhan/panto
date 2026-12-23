import AVFoundation

enum RendererError: LocalizedError {
    case noVideoTrack
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return String(localized: "The recording has no usable video track.")
        case .exportFailed(let message): return String(format: String(localized: "Export failed: %@"), message)
        }
    }
}

enum Renderer {
    struct Movie {
        let asset: AVComposition
        let video: AVVideoComposition
        let audio: AVAudioMix
        let cuts: CutList
        func playerItem() -> AVPlayerItem {
            let item = AVPlayerItem(asset: asset)
            item.videoComposition = video
            item.audioMix = audio
            return item
        }
    }

    static func prepare(input: URL, plan: EditPlan, metadata: RecordingMetadata) async throws -> Movie {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: input)
        guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw RendererError.noVideoTrack }
        let range = try await source.load(.timeRange)
        guard range.duration.isNumeric, range.duration > .zero else { throw RendererError.noVideoTrack }
        let cuts = CutList(duration: range.duration.seconds, cuts: plan.cuts)
        guard cuts.length > 0 else { throw RendererError.noVideoTrack }
        let composition = AVMutableComposition()

        func add(_ track: AVAssetTrack, type: AVMediaType, offset: Double = 0) async throws -> AVCompositionTrack? {
            let available = try await track.load(.timeRange)
            var target: AVMutableCompositionTrack?
            var position = CMTime.zero
            for span in cuts.keep {
                try Task.checkCancellation()
                let start = CMTime(seconds: span.start - offset, preferredTimescale: 60000)
                let end = CMTime(seconds: span.end - offset, preferredTimescale: 60000)
                let portion = CMTimeRange(start: start, end: end).intersection(available)
                if portion.isValid && !portion.isEmpty {
                    if target == nil {
                        target = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                    }
                    guard let target else { throw RendererError.noVideoTrack }
                    try target.insertTimeRange(portion, of: track, at: position + (portion.start - start))
                }
                position = position + (end - start)
            }
            return target
        }

        guard let videoTrack = try await add(source, type: .video, offset: -range.start.seconds) else {
            throw RendererError.noVideoTrack
        }
        var webcam: AVCompositionTrack?
        if plan.cameraVisible, let url = metadata.cameraURL(for: input) {
            let cameraAsset = AVURLAsset(url: url)
            defer { withExtendedLifetime(cameraAsset) {} }
            guard FileManager.default.fileExists(atPath: url.path),
                  let camera = try await cameraAsset.loadTracks(withMediaType: .video).first else {
                throw RendererError.exportFailed(String(localized: "Camera file missing. Turn off the camera overlay to continue."))
            }
            webcam = try await add(camera, type: .video, offset: metadata.cameraOffset)
        }
        var parameters: [AVAudioMixInputParameters] = []
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        for (index, sourceAudio) in tracks.enumerated() {
            if let audioTrack = try await add(sourceAudio, type: .audio, offset: -range.start.seconds) {
                let p = AVMutableAudioMixInputParameters(track: audioTrack)
                p.setVolume(1, at: .zero)
                if plan.ducking == true, tracks.count == 2, index == 0 {
                    try AudioDucking.apply(to: p, asset: asset, narration: tracks[1], origin: range.start.seconds, cuts: cuts)
                }
                parameters.append(p)
            }
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = parameters
        let instruction = try await SceneInstruction(screenID: videoTrack.trackID, webcamID: webcam?.trackID,
            duration: range.duration.seconds, natural: source.load(.naturalSize), transform: source.load(.preferredTransform),
            plan: plan, metadata: metadata, cuts: cuts)
        let video = AVMutableVideoComposition()
        video.customVideoCompositorClass = PantoCompositor.self
        video.frameDuration = CMTime(value: 1, timescale: 60)
        video.renderSize = instruction.canvas.size
        video.instructions = [instruction]
        return Movie(asset: composition, video: video, audio: mix, cuts: cuts)
    }

    static func render(input: URL, shots: [ZoomShot], zoom: Double) async throws -> URL {
        try await render(input: input, plan: EditPlan(shots: shots, zoom: zoom), metadata: RecordingMetadata())
    }

    static func render(input: URL, plan: EditPlan, metadata: RecordingMetadata,
                       progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws -> URL {
        let movie = try await prepare(input: input, plan: plan, metadata: metadata)
        guard let session = AVAssetExportSession(asset: movie.asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw RendererError.exportFailed(String(localized: "Could not create an export session."))
        }
        session.videoComposition = movie.video
        session.shouldOptimizeForNetworkUse = true
        session.audioMix = movie.audio
        let monitor = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case .exporting(let value) = state { await progress(value.fractionCompleted) }
            }
        }
        defer { monitor.cancel() }
        let folder = input.deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Task.checkCancellation()
        try await session.export(to: temporary, as: .mp4)
        try Task.checkCancellation()
        let base = input.deletingPathExtension().lastPathComponent
        let name = plan.shots.isEmpty ? "\(base).mp4" : "\(base) (zoom).mp4"
        let output = FileManager.default.availableURL(folder.appendingPathComponent(name))
        try FileManager.default.moveItem(at: temporary, to: output)
        return output
    }
}
