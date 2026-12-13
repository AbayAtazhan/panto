import AppKit
import AVFoundation
import ScreenCaptureKit

/// Builds a synthetic "screen recording" so the zoom pipeline can be tested
/// (and demoed) without screen-recording permissions.
enum SyntheticVideo {
    static func make(url: URL, seconds: Double, size: CGSize) throws {
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 12_000_000
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ]
        )
        writer.add(input)
        guard writer.startWriting() else {
            throw NSError(domain: "Panto", code: 1, userInfo: [NSLocalizedDescriptionKey: "synthetic writer failed"])
        }
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 30
        let frames = Int(seconds * Double(fps))
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? RendererError.noVideoTrack }
                Thread.sleep(forTimeInterval: 0.002)
            }
            guard let pool = adaptor.pixelBufferPool else { continue }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let pixelBuffer = buffer else { continue }
            draw(frame: frame, frames: frames, into: pixelBuffer, size: size)
            adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        }

        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        semaphore.wait()

        guard writer.status == .completed else {
            throw writer.error ?? NSError(domain: "Panto", code: 2, userInfo: [NSLocalizedDescriptionKey: "synthetic writer failed"])
        }
    }

    private static func draw(frame: Int, frames: Int, into buffer: CVPixelBuffer, size: CGSize) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(
                data: base,
                width: Int(size.width),
                height: Int(size.height),
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else { return }

        // CVPixelBuffer row 0 is the top row; flip once so the flipped AppKit
        // coordinate system (y down) lines up with the encoded frame.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)

        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics

        let canvas = NSRect(origin: .zero, size: size)
        NSColor(calibratedRed: 0.93, green: 0.93, blue: 0.95, alpha: 1).setFill()
        canvas.fill()

        // Browser window.
        let window = NSRect(x: 60, y: 46, width: size.width - 120, height: size.height - 92)
        let windowPath = NSBezierPath(roundedRect: window, xRadius: 16, yRadius: 16)
        NSColor.white.setFill()
        windowPath.fill()

        let chrome = NSRect(x: window.minX, y: window.minY, width: window.width, height: 46)
        NSColor(calibratedWhite: 0.97, alpha: 1).setFill()
        let chromePath = NSBezierPath(roundedRect: chrome, xRadius: 16, yRadius: 16)
        chromePath.fill()
        NSRect(x: chrome.minX, y: chrome.maxY - 16, width: chrome.width, height: 16).fill()

        for (index, color) in [NSColor(calibratedRed: 1, green: 0.37, blue: 0.34, alpha: 1),
                               NSColor(calibratedRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                               NSColor(calibratedRed: 0.26, green: 0.79, blue: 0.34, alpha: 1)].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(
                x: chrome.minX + 18 + CGFloat(index) * 22,
                y: chrome.minY + 16,
                width: 12, height: 12
            )).fill()
        }

        let urlPill = NSRect(x: chrome.midX - 170, y: chrome.minY + 11, width: 340, height: 24)
        NSColor(calibratedWhite: 0.92, alpha: 1).setFill()
        NSBezierPath(roundedRect: urlPill, xRadius: 12, yRadius: 12).fill()
        drawText("panto.app", at: NSPoint(x: urlPill.midX - 30, y: urlPill.minY + 5), size: 13, weight: .medium, color: NSColor(calibratedWhite: 0.45, alpha: 1))

        // Nav.
        drawText("Panto", at: NSPoint(x: window.minX + 34, y: window.minY + 70), size: 22, weight: .bold, color: NSColor(calibratedWhite: 0.12, alpha: 1))
        for (index, item) in ["Product", "Pricing", "Docs"].enumerated() {
            drawText(item, at: NSPoint(x: window.minX + 150 + CGFloat(index) * 96, y: window.minY + 76), size: 14, weight: .medium, color: NSColor(calibratedWhite: 0.42, alpha: 1))
        }
        drawText("Sign in", at: NSPoint(x: window.maxX - 90, y: window.minY + 76), size: 14, weight: .medium, color: NSColor(calibratedWhite: 0.42, alpha: 1))

        // Hero.
        let hero = "Ship features 2x faster."
        drawText(hero, at: NSPoint(x: window.minX + 46, y: window.minY + 168), size: 52, weight: .bold, color: NSColor(calibratedWhite: 0.10, alpha: 1))
        drawText("The all-in-one workspace for small teams.", at: NSPoint(x: window.minX + 46, y: window.minY + 240), size: 22, weight: .regular, color: NSColor(calibratedWhite: 0.45, alpha: 1))

        // CTA button.
        let cta = NSRect(x: window.minX + 46, y: window.minY + 300, width: 250, height: 64)
        NSColor(calibratedRed: 0.98, green: 0.40, blue: 0.18, alpha: 1).setFill()
        NSBezierPath(roundedRect: cta, xRadius: 14, yRadius: 14).fill()
        drawText("Start free trial", at: NSPoint(x: cta.minX + 42, y: cta.minY + 20), size: 21, weight: .semibold, color: .white)
        drawText("Book a demo →", at: NSPoint(x: cta.maxX + 34, y: cta.minY + 20), size: 19, weight: .medium, color: NSColor(calibratedWhite: 0.35, alpha: 1))

        // Chart card.
        let card = NSRect(x: window.maxX - 500, y: window.minY + 150, width: 450, height: 330)
        NSColor(calibratedWhite: 0.985, alpha: 1).setFill()
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 18, yRadius: 18)
        cardPath.fill()
        NSColor(calibratedWhite: 0.90, alpha: 1).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()
        drawText("Weekly active teams", at: NSPoint(x: card.minX + 24, y: card.minY + 24), size: 17, weight: .semibold, color: NSColor(calibratedWhite: 0.25, alpha: 1))
        drawText("+38% vs last week", at: NSPoint(x: card.minX + 24, y: card.minY + 50), size: 13, weight: .medium, color: NSColor(calibratedRed: 0.10, green: 0.62, blue: 0.35, alpha: 1))

        let bars: [CGFloat] = [0.34, 0.46, 0.40, 0.58, 0.66, 0.62, 0.80, 0.92]
        let chartRect = NSRect(x: card.minX + 26, y: card.minY + 86, width: card.width - 52, height: card.height - 116)
        for (index, value) in bars.enumerated() {
            let barWidth = chartRect.width / CGFloat(bars.count) - 10
            let height = chartRect.height * value
            let rect = NSRect(
                x: chartRect.minX + CGFloat(index) * (barWidth + 10),
                y: chartRect.minY + chartRect.height - height,
                width: barWidth,
                height: height
            )
            let color = index == bars.count - 1
                ? NSColor(calibratedRed: 0.98, green: 0.40, blue: 0.18, alpha: 1)
                : NSColor(calibratedRed: 0.88, green: 0.88, blue: 0.93, alpha: 1)
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        }

        // Recent activity card.
        let list = NSRect(x: window.maxX - 500, y: window.minY + 510, width: 450, height: 200)
        NSColor(calibratedWhite: 0.985, alpha: 1).setFill()
        let listPath = NSBezierPath(roundedRect: list, xRadius: 18, yRadius: 18)
        listPath.fill()
        NSColor(calibratedWhite: 0.90, alpha: 1).setStroke()
        listPath.lineWidth = 1
        listPath.stroke()
        drawText("Recent activity", at: NSPoint(x: list.minX + 24, y: list.minY + 22), size: 17, weight: .semibold, color: NSColor(calibratedWhite: 0.25, alpha: 1))
        for index in 0..<3 {
            NSColor(calibratedWhite: 0.86, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(
                x: list.minX + 24,
                y: list.minY + 68 + CGFloat(index) * 38,
                width: list.width - 48 - CGFloat(index) * 30,
                height: 14
            ), xRadius: 7, yRadius: 7).fill()
        }

        // Cursor + click ripples.
        let time = Double(frame) / 30.0
        let ctaPoint = NSPoint(x: cta.midX, y: cta.midY)
        let chartPoint = NSPoint(x: card.midX + 60, y: card.midY)
        let startPoint = NSPoint(x: size.width * 0.55, y: size.height * 0.88)

        var cursor = startPoint
        if time < 2.0 {
            cursor = lerp(startPoint, ctaPoint, smoothstep(time / 2.0))
        } else if time < 5.0 {
            cursor = lerp(ctaPoint, chartPoint, smoothstep((time - 2.0) / 3.0))
        } else {
            cursor = chartPoint
        }

        for click in [2.0, 5.0] {
            let age = time - click
            guard age >= 0, age < 0.5 else { continue }
            let radius = 18 + age * 120
            let ripple = NSBezierPath(ovalIn: NSRect(
                x: cursor.x - radius, y: cursor.y - radius,
                width: radius * 2, height: radius * 2
            ))
            NSColor(calibratedRed: 0.98, green: 0.40, blue: 0.18, alpha: 0.55 * (1 - age / 0.5)).setStroke()
            ripple.lineWidth = 4
            ripple.stroke()
        }

        let pointer = NSBezierPath()
        pointer.move(to: cursor)
        pointer.line(to: NSPoint(x: cursor.x, y: cursor.y + 30))
        pointer.line(to: NSPoint(x: cursor.x + 8, y: cursor.y + 23))
        pointer.line(to: NSPoint(x: cursor.x + 18, y: cursor.y + 27))
        pointer.close()
        NSColor.black.withAlphaComponent(0.85).setFill()
        pointer.fill()
        NSColor.white.setStroke()
        pointer.lineWidth = 2
        pointer.stroke()

        NSGraphicsContext.restoreGraphicsState()
    }

    private static func lerp(_ a: NSPoint, _ b: NSPoint, _ t: Double) -> NSPoint {
        let clamped = min(max(t, 0), 1)
        return NSPoint(x: a.x + (b.x - a.x) * clamped, y: a.y + (b.y - a.y) * clamped)
    }

    private static func smoothstep(_ value: Double) -> Double {
        let x = min(max(value, 0), 1)
        return x * x * (3 - 2 * x)
    }

    private static func drawText(_ string: String, at point: NSPoint, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        (string as NSString).draw(at: point, withAttributes: attributes)
    }
}

enum SelfTest {
    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("panto-selftest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let raw = directory.appendingPathComponent("raw.mov")
        print("• building synthetic recording…")
        try SyntheticVideo.make(url: raw, seconds: 8, size: CGSize(width: 1280, height: 800))

        let events = [
            ZoomEvent(t: 2.0, x: 0.213, y: 0.415),
            ZoomEvent(t: 5.0, x: 0.78, y: 0.40)
        ]
        let shots = ZoomMath.shots(from: events)
        print("• shots: \(shots.map { String(format: "%.2f–%.2f @ (%.2f, %.2f)", $0.start, $0.end, $0.x, $0.y) })")

        print("• rendering zoom…")
        let output = try await Renderer.render(input: raw, shots: shots, zoom: 2.0)
        print("• output: \(output.path)")

        let frames = directory.appendingPathComponent("frames", isDirectory: true)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        try await Frames.save(from: output, times: [1.0, 2.3, 5.3], to: frames)
        print("• frames: \(frames.path)")
        print("• checking camera bounds, editing, preview and export…")
        try validateCamera()
        try validateSettings()
        try await validateEditor(raw: raw, shots: shots)
        let preview = try await Renderer.prepare(input: raw, plan: EditPlan(shots: shots, zoom: 2), metadata: RecordingMetadata()).video
        try check(preview.renderSize == CGSize(width: 1280, height: 800), "preview size")
        try await validateCapture(in: directory)
        try await validateFragments(in: directory)
        try await validateGroup()
        try await validateStudio(raw: raw, shots: shots)
        print("OK")
    }
}

enum Frames {
    static func save(from url: URL, times: [Double], to directory: URL) async throws {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        for time in times {
            let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
            let representation = NSBitmapImageRep(cgImage: image)
            guard let data = representation.representation(using: .png, properties: [:]) else { continue }
            try data.write(to: directory.appendingPathComponent(String(format: "frame-%.1f.png", time)))
        }
    }
}

extension SelfTest {
    private static func check(_ condition: Bool, _ label: String) throws {
        if !condition { throw RendererError.exportFailed("Self-test failed: \(label)") }
    }

    private static func validateSettings() throws {
        let suite = "panto.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        for option in [AppSettings.Controls.floating, .notch, .menu] {
            settings.controls = option
            try check(AppSettings(defaults: defaults).controls == option, "saved controls")
        }
        settings.hotKey = HotKeyCombo(keyCode: 6, modifiers: 0, label: "Z")
        settings.editable = false
        settings.countdownEnabled = false
        settings.clean = false
        settings.details = false
        settings.zoom = 99
        let restored = AppSettings(defaults: defaults)
        try check(!restored.editable && !restored.countdownEnabled && !restored.clean && !restored.details, "recorder preferences")
        try check(restored.hotKey == .fallback && restored.zoom == 3, "invalid preferences")
    }

    private static func validateCamera() throws {
        let events = [ZoomEvent(t: 1, x: 0.2, y: 0.2), ZoomEvent(t: 1.4, x: 0.22, y: 0.21),
                      ZoomEvent(t: 6, x: 0.8, y: 0.8)]
        let merged = ZoomMath.shots(from: events)
        try check(merged.count == 2 && merged[0].end > 2, "click grouping")
        try check(ZoomMath.state(at: 4, shots: merged, maxZoom: 2).scale == 1, "idle camera")
        try check(ZoomMath.state(at: 1.5, shots: merged, maxZoom: 2.4).scale == 2.4, "peak zoom")
        try check(ZoomMath.smoothstep(-3) == 0 && ZoomMath.smoothstep(4) == 1 && ZoomMath.smoothstep(0.5) == 0.5, "smoothstep")
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        var camera = ZoomCamera()
        for index in 0...240 {
            let scale = 1 + 2 * ZoomMath.weight(at: Double(index) / 60, start: 1, end: 3, fade: 0.32)
            let matrix = camera.advance(scale: scale, x: index < 120 ? 0 : 1, y: 1, size: bounds.size)
            try check(bounds.applying(matrix).contains(bounds.insetBy(dx: 0.001, dy: 0.001)), "camera exposed an edge")
        }
        let screen = CGRect(x: -900, y: 40, width: 900, height: 600)
        let click = RawClick(point: CGPoint(x: -450, y: 490), frame: screen, host: 100.95)!
        try check(click.x == 0.5 && click.y == 0.25, "display origin")
        let shots = ZoomMath.timeline(clicks: [click], manual: [click], start: 100, duration: 1)
        try check(shots.count == 2 && shots.allSatisfy { $0.end == 1 }, "end of timeline")
    }

    @MainActor
    private static func validateEditor(raw: URL, shots: [ZoomShot]) throws {
        let result = Recorder.Result(url: raw, shots: shots, duration: 8, hasSystemAudio: false,
                                     hasMicrophone: false, width: 1280, height: 800)
        let model = EditorModel(result: result, zoom: 2)
        model.addShot(at: CGPoint(x: 0.25, y: 0.6))
        try check(model.shots.count == 3 && model.selected == 0, "add and select")
        model.deleteSelected()
        try check(model.shots == shots, "delete")
        model.undo()
        try check(model.shots.count == 3, "undo")
        model.redo()
        try check(model.shots == shots, "redo")
        model.moveShot(0, to: 20)
        try check(model.shots[0].end == 8, "drag past end")
        model.close()
    }

    // Exercise the actual HEVC writer and both AAC inputs without capturing
    // anything from the desktop or asking for device access.
    @MainActor
    private static func validateGroup() throws {
        var options = Recorder.Options(displayID: 42, systemAudio: true, microphone: true, trigger: .both, webcam: true)
        let configs = RecordingGroup.configurations(primary: options, additional: [43, 42, 43, 44])
        try check(configs.map(\.displayID) == [42, 43, 44] && configs[0].webcam && configs[0].microphone, "display selection")
        try check(configs.dropFirst().allSatisfy { !$0.systemAudio && !$0.microphone && !$0.webcam }, "duplicate audio")
        options.target.mode = .window
        try check(RecordingGroup.configurations(primary: options, additional: [43]).count == 1, "window scope")
        var values: [CGFloat] = []
        for profile in [MotionProfile.natural, .snappy, .off] {
            var camera = ZoomCamera(profile: profile)
            values.append(camera.advance(scale: 2, x: 0.7, y: 0.5, size: CGSize(width: 100, height: 100)).tx)
        }
        try check(values[0] > values[1] && values[1] > values[2], "motion profiles")
    }

    private static func validateFragments(in directory: URL) async throws {
        print("• validating interrupted movie fragments…")
        let config = SCStreamConfiguration()
        config.width = 640
        config.height = 360
        let url = directory.appendingPathComponent("live.mov")
        let snapshot = directory.appendingPathComponent("interrupted.mov")
        let output = try CaptureOutput(url: url, configuration: config)
        defer { output.cancel() }
        var pixel: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &pixel)
        guard let pixel else { throw RendererError.noVideoTrack }
        CVPixelBufferLockBaseAddress(pixel, [])
        memset(CVPixelBufferGetBaseAddress(pixel), 125, CVPixelBufferGetDataSize(pixel))
        CVPixelBufferUnlockBaseAddress(pixel, [])
        for frame in 0..<600 {
            var budget = 4000
            while !output.readyForTestFrame {
                guard budget > 0 else { throw RendererError.noVideoTrack }
                budget -= 1
                try await Task.sleep(for: .milliseconds(1))
            }
            output.queue.sync { output.appendFrame(pixel, at: CMTime(value: Int64(frame), timescale: 60)) }
        }
        try await Task.sleep(for: .milliseconds(300))
        // Copy only what has already reached the file. Never call finishWriting on the copy.
        try FileManager.default.copyItem(at: url, to: snapshot)
        let interrupted = AVURLAsset(url: snapshot)
        let duration = try await interrupted.load(.duration).seconds
        try check(duration >= 2, "no usable fragment")
        let image = try await AVAssetImageGenerator(asset: interrupted).image(at: CMTime(seconds: 1, preferredTimescale: 60))
        try check(image.image.width == 640, "interrupted video frame")
        print("• recovered \(duration)s from an unfinalized 10s capture")
    }

    private static func validateCapture(in directory: URL) async throws {
        print("• checking static frames, two audio inputs and export without zoom…")
        let config = SCStreamConfiguration()
        config.width = 640
        config.height = 360
        config.captureMicrophone = true
        config.capturesAudio = true
        let url = directory.appendingPathComponent("static.mov")
        let output = try CaptureOutput(url: url, configuration: config)
        try output.queue.sync {
            var frame: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &frame)
            guard let frame else { throw RendererError.noVideoTrack }
            CVPixelBufferLockBaseAddress(frame, [])
            memset(CVPixelBufferGetBaseAddress(frame), 96, CVPixelBufferGetDataSize(frame))
            CVPixelBufferUnlockBaseAddress(frame, [])
            output.appendFrame(frame, at: CMTime(seconds: 100, preferredTimescale: 600))
        }
        for index in 0..<30 {
            if index == 5 { output.setPaused(true, at: 100.5) }
            if index == 25 { output.setPaused(false, at: 102.5) }
            try output.queue.sync {
                let pts = CMTime(value: Int64(4_800_000 + index * 4800), timescale: 48_000)
                try output.appendAudio(audio(channels: 2, pts: pts), microphone: false)
                try output.appendAudio(audio(channels: 1, pts: pts), microphone: true)
            }
        }
        let result = try await output.finish(at: 103, clicks: [], manual: [],
            path: [PointerSample(t: 99.95, x: 0.2, y: 0.3, click: true)])
        try check(result.metadata.path == [PointerSample(t: 0, x: 0.2, y: 0.3)], "initial cursor without phantom click")
        try check(result.hasSystemAudio && result.hasMicrophone, "missing audio")
        let raw = AVURLAsset(url: result.url)
        let tracks = try await raw.loadTracks(withMediaType: .audio)
        try check(tracks.count == 2, "separate audio tracks")
        for track in tracks {
            try check(abs(try await track.load(.timeRange).duration.seconds - 1) < 0.05, "pause audio timing")
        }
        try check(abs(try await raw.load(.duration).seconds - 1) < 0.05, "static frame duration")
        var audioPlan = EditPlan(shots: [], zoom: 2)
        audioPlan.ducking = true
        let ducked = try await Renderer.prepare(input: url, plan: audioPlan, metadata: RecordingMetadata())
        var from: Float = 0, to: Float = 0
        var interval = CMTimeRange.zero
        let found = ducked.audio.inputParameters.first?.getVolumeRamp(for: CMTime(seconds: 0.05, preferredTimescale: 600),
            startVolume: &from, endVolume: &to, timeRange: &interval) ?? false
        try check(found && to < from, "ducking ramp")
        let voice = try audio(channels: 1, pts: .zero)
        guard let loud = CaptureOutput.amplify(voice, gain: 2),
              let rawBuffer = voice.dataBuffer, let loudBuffer = loud.dataBuffer else { throw RendererError.noVideoTrack }
        func value(_ buffer: CMBlockBuffer) -> Float {
            var sample: Float = 0
            _ = CMBlockBufferCopyDataBytes(buffer, atOffset: 120, dataLength: 4, destination: &sample)
            return sample
        }
        try check(abs(value(rawBuffer) - 0.15) < 0.001 && abs(value(loudBuffer) - 0.30) < 0.001, "microphone gain")
        let existing = url.deletingPathExtension().appendingPathExtension("mp4")
        let sentinel = Data("keep".utf8)
        try sentinel.write(to: existing)
        let rendered = try await Renderer.render(input: url, shots: [], zoom: 2)
        try check(rendered != url && rendered.pathExtension == "mp4", "unzoomed export")
        try check(try Data(contentsOf: existing) == sentinel, "overwrote existing export")
        let movie = AVURLAsset(url: rendered)
        try check(try await movie.loadTracks(withMediaType: .audio).count == 1, "mixed audio")
        try check(abs(try await movie.load(.duration).seconds - 1) < 0.05, "export duration")
        let cancelled = Task { try await Renderer.render(input: url, shots: [], zoom: 2) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            throw RendererError.exportFailed("cancelled export completed")
        } catch is CancellationError {}
    }

    private static func audio(channels: AVAudioChannelCount, pts: CMTime) throws -> CMSampleBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: channels)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        pcm.frameLength = 4800
        for channel in 0..<Int(channels) {
            for n in 0..<4800 {
                pcm.floatChannelData![channel][n] = 0.15 * sin(Float(n) * .pi * Float(channels) / 60)
            }
        }
        var sample: CMSampleBuffer?
        let code = CMAudioSampleBufferCreateWithPacketDescriptions(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil,
            refcon: nil, formatDescription: format.formatDescription, sampleCount: 4800,
            presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sample)
        guard code == noErr, let sample else { throw RendererError.exportFailed("audio buffer") }
        try sample.setDataBuffer(fromAudioBufferList: pcm.audioBufferList)
        return sample
    }
}

extension SelfTest {
    /// Optional integration test. Capture only a synthetic window owned by this
    /// process. Never request access or fall back to capturing a whole display.
    @MainActor
    static func windowCapture() async throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw Recorder.RecorderError.captureFailed("This test requires existing Screen Recording access.")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let panel = NSPanel(contentRect: NSRect(x: 40, y: 80, width: 480, height: 270),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = true
        panel.hasShadow = false
        panel.backgroundColor = .systemIndigo
        let label = NSTextField(labelWithString: "Panto  •  Video test")
        label.font = .systemFont(ofSize: 24, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: 100, y: 120))
        panel.contentView?.addSubview(label)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(250))
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: {
            $0.windowID == CGWindowID(panel.windowNumber) && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }) else { throw Recorder.RecorderError.noDisplay }
        guard let displayID = panel.screen?.pantoDisplayID else { throw Recorder.RecorderError.noDisplay }
        let choice = CaptureChoice(pid: ProcessInfo.processInfo.processIdentifier, windowID: window.windowID, name: "Test")
        let source = try await CaptureTarget(mode: .window, choice: choice).resolve(displayID: displayID)
        try await testStream(filter: source.filter, configuration: source.configuration, panel: panel)
        // Crop the test process's own layer. Never pass a display-wide filter to SCStream.
        guard let screen = panel.screen else { throw Recorder.RecorderError.noDisplay }
        let crop = CGRect(x: panel.frame.minX - screen.frame.minX + 16, y: screen.frame.maxY - panel.frame.maxY + 16,
                          width: 400, height: 224)
        let region = try await CaptureTarget(mode: .area, area: crop).resolve(displayID: displayID)
        let process = CaptureChoice(pid: ProcessInfo.processInfo.processIdentifier, windowID: nil, name: "Test")
        let isolated = try await CaptureTarget(mode: .application, choice: process).resolve(displayID: displayID)
        try check(region.configuration.sourceRect == crop, "source rectangle")
        try check(region.frame.minX == panel.frame.minX + 16 && region.frame.maxY == panel.frame.maxY - 16, "pointer rectangle")
        panel.backgroundColor = .systemIndigo
        print("• application filter with isolated region")
        try await testStream(filter: isolated.filter, configuration: region.configuration, panel: panel)
    }

    @MainActor
    private static func testStream(filter: SCContentFilter, configuration config: SCStreamConfiguration, panel: NSPanel) async throws {
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        config.captureMicrophone = false
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("panto-window-\(UUID().uuidString).mov")
        let output = try CaptureOutput(url: url, configuration: config, filter: filter)
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        try await stream.startCapture()
        try await Task.sleep(for: .milliseconds(500))
        output.setPaused(true, at: CACurrentMediaTime())
        panel.backgroundColor = .systemRed
        try await Task.sleep(for: .milliseconds(650))
        panel.backgroundColor = .systemBlue
        try await Task.sleep(for: .milliseconds(200))
        output.setPaused(false, at: CACurrentMediaTime())
        try await Task.sleep(for: .seconds(1))
        let stop = CACurrentMediaTime()
        try await stream.stopCapture()
        let result = try await output.finish(at: stop, clicks: [], manual: [])
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        try check((1.0...1.95).contains(duration), "real capture duration \(duration)")
        try check(abs(duration - result.duration) < 0.1, "editor duration")
        let videos = try await asset.loadTracks(withMediaType: .video)
        guard let video = videos.first else { throw RendererError.noVideoTrack }
        let size = try await video.load(.naturalSize)
        try check(Int(size.width) == config.width && Int(size.height) == config.height, "stream size")
        try check(try await asset.loadTracks(withMediaType: .audio).isEmpty, "unexpected audio")
        let reader = try AVAssetReader(asset: asset)
        let pixels = AVAssetReaderTrackOutput(track: video, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(pixels)
        guard reader.startReading() else { throw RendererError.noVideoTrack }
        var blueAt: Double?
        while let sample = pixels.copyNextSampleBuffer(), let buffer = sample.imageBuffer {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw RendererError.noVideoTrack }
            let color = base.advanced(by: CVPixelBufferGetBytesPerRow(buffer) * 20 + 80).assumingMemoryBound(to: UInt8.self)
            try check(color[0] > color[2], "paused red frame in movie")
            if blueAt == nil && Int(color[1]) - Int(color[2]) > 40 { blueAt = sample.presentationTimeStamp.seconds }
        }
        try check(reader.status == .completed && (0.25...0.72).contains(blueAt ?? -1), "stale frame after pause, blue at \(blueAt ?? -1)")
        print("• first refreshed frame at \(blueAt ?? -1)s")
        print("OK • \(duration)s • \(url.path)")
    }
}

extension SelfTest {
    static func stress() async throws {
        for (seconds, fps) in [(3600, 60), (10800, 2)] {
            let config = SCStreamConfiguration()
            config.width = 640
            config.height = 360
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("panto-long-\(UUID()).mov")
            defer { try? FileManager.default.removeItem(at: url) }
            let output = try CaptureOutput(url: url, configuration: config)
            var buffers = [CVPixelBuffer]()
            for pixel in [44, 125, 190, 233] {
                var buffer: CVPixelBuffer?
                CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &buffer)
                guard let buffer else { throw RendererError.noVideoTrack }
                CVPixelBufferLockBaseAddress(buffer, [])
                memset(CVPixelBufferGetBaseAddress(buffer), Int32(pixel), CVPixelBufferGetDataSize(buffer))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                buffers.append(buffer)
            }
            print("• accelerated \(seconds)s HEVC at \(fps) fps")
            for i in 0..<(seconds * fps) {
                var attempts = 0
                while !output.readyForTestFrame {
                    try await Task.sleep(for: .milliseconds(1))
                    attempts += 1
                    if attempts > 8000 { throw RendererError.exportFailed("encoder stalled") }
                }
                output.queue.sync {
                    let time = CMTime(value: Int64(i), timescale: Int32(fps))
                    output.appendFrame(buffers[(i / fps) % 4], at: time)
                }
                if i % (fps * 900) == 0 { print("  \(i / fps)s") }
            }
            let pointCount: Int = seconds * 30
            var points: [PointerSample] = []
            points.reserveCapacity(pointCount)
            var shots: [ZoomShot] = []
            for index in 0..<pointCount {
                let t = Double(index) / 30.0
                let x: Double = sin(Double(index) * 0.02) * 0.45 + 0.5
                let clicked = index.isMultiple(of: 120)
                points.append(PointerSample(t: t, x: x, y: 0.5, click: clicked))
                if clicked { shots.append(ZoomShot(start: t, end: t + 1.5, x: x, y: 0.5)) }
            }
            let result = try await output.finish(at: Double(seconds), clicks: [], manual: [], path: points)
            let asset = AVURLAsset(url: url)
            try check(abs(try await asset.load(.duration).seconds - Double(seconds)) < 0.1, "long movie duration")
            let movie = try await Renderer.prepare(input: url, plan: EditPlan(shots: shots, zoom: 2), metadata: result.metadata)
            let images = AVAssetImageGenerator(asset: movie.asset)
            images.videoComposition = movie.video
            for t in [1, seconds / 2, seconds - 1] {
                let frame = try await images.image(at: CMTime(value: Int64(t), timescale: 1))
                try check(frame.image.width == 640, "long render")
            }
            print("OK • \(seconds * fps) frames supplied, \(points.count) pointer events, \(shots.count) zooms")
        }
    }
}

extension SelfTest {
    @MainActor
    private static func validateStudio(raw: URL, shots: [ZoomShot]) async throws {
        print("• testing recovery, cursor, camera overlay, cuts and vertical export…")
        let metadata = RecordingMetadata(path: [
            PointerSample(t: 0, x: 0.3, y: 0.5),
            PointerSample(t: 1.5, x: 0.4, y: 0.6, click: true),
            PointerSample(t: 1.54, x: 0.46, y: 0.6)
        ], cameraFile: raw.lastPathComponent, cameraOffset: 0.25)
        let result = Recorder.Result(url: raw, shots: shots, duration: 8, hasSystemAudio: false,
            hasMicrophone: false, width: 1280, height: 800, metadata: metadata)
        let store = ProjectStore(directory: raw.deletingLastPathComponent().appendingPathComponent("Projects"))
        let model = EditorModel(result: result, zoom: 2, store: store)
        model.plan.shots[0].strength = 2.8
        model.removeRange(0, 1)
        model.removeRange(2, 3)
        model.removeRange(2.5, 6)
        model.removeRange(7, 8)
        try check(model.cuts.length == 2 && model.cuts.sourceTime(1) == 6, "overlapping cuts")
        model.undo()
        try check(model.cuts.length == 3, "undo cut")
        model.redo()
        model.plan.motionProfile = .snappy
        model.plan.ducking = true
        model.plan.inset = 0.07
        model.plan.corner = 0.05
        model.plan.background = .ocean
        model.plan.preset = .portrait
        model.plan.captions = [Caption(span: Span(start: 1, end: 1.95), text: "你好，世界 · Привет · Panto")]
        try await Task.sleep(for: .milliseconds(560))
        guard let saved = try store.load(raw) else { throw RendererError.exportFailed("no project") }
        try check(saved.0.edits == model.plan && saved.1.path == metadata.path, "autosave")
        let restored = EditorModel(result: result, zoom: 1.5, store: store, saved: saved)
        try check(restored.plan == model.plan, "restore project")
        let output = try await Renderer.render(input: raw, plan: restored.plan, metadata: restored.metadata)
        let movie = AVURLAsset(url: output)
        try check(abs(try await movie.load(.duration).seconds - 2) < 0.04, "cut duration")
        let tracks = try await movie.loadTracks(withMediaType: .video)
        try check(try await tracks[0].load(.naturalSize) == CGSize(width: 1080, height: 1920), "portrait output")
        print("• portrait: \(output.path)")
        try await Frames.save(from: output, times: [0.55, 1.5], to: raw.deletingLastPathComponent())
        let cuts = CutList(duration: 8, cuts: model.plan.cuts)
        try check(cuts.sourceTime(cuts.outputTime(6.2)) == 6.2, "time conversion")
        restored.close()
        model.close()
        var clock = CaptureClock()
        clock.setPaused(true, at: 1)
        try check(clock.timestamp(1.5) == nil && clock.end(10) == 1, "paused")
        clock.setPaused(false, at: 10)
        try check(clock.timestamp(9) == nil && clock.timestamp(11) == 2, "resume")
        clock.setPaused(true, at: 12)
        clock.setPaused(false, at: 14)
        try check(clock.end(16) == 5, "multiple pauses")
    }
}
