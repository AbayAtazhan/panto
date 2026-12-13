import AVFoundation

/// Measure short windows of narration in the original media. Work in source
/// time until cuts have been applied, then build non-overlapping volume ramps.
enum AudioDucking {
    static func apply(to mix: AVMutableAudioMixInputParameters, asset: AVAsset, narration: AVAssetTrack,
                      origin: Double, cuts: CutList) throws {
        let reader = try AVAssetReader(asset: asset)
        let audio = AVAssetReaderTrackOutput(track: narration, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        guard reader.canAdd(audio) else { throw RendererError.exportFailed(String(localized: "No audio")) }
        reader.add(audio)
        guard reader.startReading() else { throw reader.error ?? Captioning.Failure.noAudio }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var spans: [Span] = []
        var cursor = 0
        var offset = 0.0
        while let sample = audio.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let start = sample.presentationTimeStamp.seconds - origin
            let end = start + sample.duration.seconds
            while cursor < cuts.keep.count, cuts.keep[cursor].end <= start {
                offset += cuts.keep[cursor].length
                cursor += 1
            }
            guard cursor < cuts.keep.count else { break }
            let section = cuts.keep[cursor]
            guard end > section.start, let buffer = sample.dataBuffer else { continue }
            let count = CMBlockBufferGetDataLength(buffer) / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            var values = [Float](repeating: 0, count: count)
            let code = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard code == noErr else { throw Captioning.Failure.noAudio }
            // About -35 dBFS RMS. Merge syllables and allow a short release.
            guard values.reduce(Float(0), { $0 + $1 * $1 }) > Float(count) * 0.00032 else { continue }
            let lo = max(0, offset + max(start - section.start, 0) - 0.10)
            let hi = min(cuts.length, offset + min(end, section.end) - section.start + 0.32)
            if let last = spans.last, lo <= last.end + 0.08 {
                spans[spans.count - 1].end = max(hi, last.end)
            } else { spans.append(Span(start: lo, end: hi)) }
        }
        if reader.status == .failed { throw reader.error ?? Captioning.Failure.noAudio }
        func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 60000) }
        for span in spans where span.length > 0.002 {
            let fadeIn = min(0.1, span.length / 3)
            let fadeOut = min(0.22, span.length / 3)
            mix.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0.22,
                timeRange: CMTimeRange(start: time(span.start), end: time(span.start + fadeIn)))
            mix.setVolumeRamp(fromStartVolume: 0.22, toEndVolume: 1,
                timeRange: CMTimeRange(start: time(span.end - fadeOut), end: time(span.end)))
        }
    }
}
