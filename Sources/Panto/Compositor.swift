import AVFoundation
import CoreImage
import CoreText

private extension Array {
    func latest(through time: Double, key: (Element) -> Double) -> Element? {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if key(self[mid]) <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : self[low - 1]
    }
}

struct CameraPath {
    struct Key {
        let t: Double
        let transform: CGAffineTransform
    }
    var keys: [Key] = []

    init(plan: EditPlan, duration: Double, size: CGSize) throws {
        let sorted = plan.shots.sorted { $0.start < $1.start }
        var active: [ZoomShot] = []
        var index = 0, frame = 0
        var camera = ZoomCamera(profile: plan.motionProfile ?? .natural)
        var previous = CGAffineTransform.identity
        let fade = 0.32
        while Double(frame) / 60 < duration {
            try Task.checkCancellation()
            let time = Double(frame) / 60
            active.removeAll { $0.end + fade <= time }
            while index < sorted.count, sorted[index].start - fade <= time {
                active.append(sorted[index])
                index += 1
            }
            if active.isEmpty && previous == .identity {
                guard index < sorted.count else { break }
                frame = max(frame + 1, Int((sorted[index].start - fade) * 60))
                continue
            }
            let state = ZoomMath.state(at: time, shots: active, maxZoom: plan.zoom, fade: fade)
            let transform = camera.advance(scale: state.scale, x: state.x, y: state.y, size: size)
            if transform != previous {
                keys.append(Key(t: time, transform: transform))
                previous = transform
            }
            frame += 1
        }
    }

    func value(at t: Double) -> CGAffineTransform {
        keys.latest(through: t + 0.000001, key: { $0.t })?.transform ?? .identity
    }
}

struct PointerPath {
    let samples: [PointerSample]
    let clicks: [PointerSample]

    init(_ points: [PointerSample], smooth: Bool, profile: MotionProfile = .natural) {
        clicks = points.filter(\.click)
        guard smooth, profile != .off else { samples = points; return }
        let window = profile == .snappy ? 0.048 : 0.095
        // Use a symmetric time window so smoothing does not introduce lag.
        samples = points.enumerated().map { index, sample in
            guard sample.visible, !sample.click else { return sample }
            var x = sample.x, y = sample.y, sum = 1.0
            for j in max(0, index - 3)...min(points.count - 1, index + 3) where j != index {
                let neighbor = points[j]
                let distance = abs(neighbor.t - sample.t)
                guard neighbor.visible, distance < window else { continue }
                let weight = (1 - distance / window) * (neighbor.click ? 4 : 1)
                x += weight * neighbor.x
                y += weight * neighbor.y
                sum += weight
            }
            return PointerSample(t: sample.t, x: x / sum, y: y / sum)
        }
    }

    func position(at t: Double) -> PointerSample? {
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].t <= t { low = mid + 1 } else { high = mid }
        }
        guard low > 0, samples[low - 1].visible else { return nil }
        var point = samples[low - 1]
        if low < samples.count {
            let next = samples[low]
            let gap = next.t - point.t
            if next.visible, gap > 0, gap < 0.12 {
                let amount = (t - point.t) / gap
                point.x += (next.x - point.x) * amount
                point.y += (next.y - point.y) * amount
            }
        }
        return point
    }
}

final class SceneInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let requiredSourceTrackIDs: [NSValue]?
    let screenID: CMPersistentTrackID
    let webcamID: CMPersistentTrackID?
    let camera: CameraPath
    let pointer: PointerPath
    let plan: EditPlan
    let cuts: CutList
    let source: CGRect
    let orientation: CGAffineTransform
    let canvas: CGRect
    let content: CGRect
    let background: CIImage
    let mask: CIImage?
    let arrow: CIImage?
    let ring: CIImage?

    init(screenID: CMPersistentTrackID, webcamID: CMPersistentTrackID?, duration: Double,
         natural: CGSize, transform: CGAffineTransform, plan: EditPlan,
         metadata: RecordingMetadata, cuts: CutList) throws {
        self.plan = plan
        self.cuts = cuts
        self.screenID = screenID
        self.webcamID = webcamID
        requiredSourceTrackIDs = [screenID, webcamID].compactMap { $0.map { NSNumber(value: $0) } }
        timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: cuts.length, preferredTimescale: 60000))
        let bounds = CGRect(origin: .zero, size: natural).applying(transform)
        source = CGRect(origin: .zero, size: bounds.size)
        orientation = Self.flip(natural.height).concatenating(transform)
            .concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(Self.flip(bounds.height))
        canvas = CGRect(origin: .zero, size: plan.preset.size(for: bounds.size))
        let padding = min(canvas.width, canvas.height) * plan.inset
        content = AVMakeRect(aspectRatio: bounds.size, insideRect: canvas.insetBy(dx: padding, dy: padding))
        camera = try CameraPath(plan: plan, duration: duration, size: bounds.size)
        pointer = PointerPath(metadata.path, smooth: plan.smoothing, profile: plan.motionProfile ?? .natural)
        arrow = Self.symbol(style: plan.pointer)
        ring = Self.symbol(style: nil)
        let colors: (CIColor, CIColor)
        switch plan.background {
        case .graphite: colors = (CIColor(red: 0.18, green: 0.19, blue: 0.22), .black)
        case .dusk: colors = (CIColor(red: 1, green: 0.46, blue: 0.5), CIColor(red: 0.27, green: 0.12, blue: 0.78))
        case .ocean: colors = (CIColor(red: 0.22, green: 0.91, blue: 0.83), CIColor(red: 0.06, green: 0.16, blue: 0.59))
        case .paper: colors = (.white, CIColor(red: 0.83, green: 0.86, blue: 0.93))
        }
        var bg = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: canvas.height), "inputPoint1": CIVector(x: canvas.width, y: 0),
            "inputColor0": colors.0, "inputColor1": colors.1
        ])!.outputImage!.cropped(to: canvas)
        if content != canvas || plan.corner > 0 {
            let radius = min(content.width, content.height) * plan.corner
            let shape = Self.rounded(content, radius: radius)
            mask = shape
            if plan.shadow {
                let blur = min(content.width, content.height) * 0.032
                let shade = shape.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5)
                ]).applyingGaussianBlur(sigma: blur).transformed(by: CGAffineTransform(translationX: 0, y: -blur * 0.5))
                bg = shade.composited(over: bg).cropped(to: canvas)
            }
        } else { mask = nil }
        background = bg
    }

    private static func flip(_ height: Double) -> CGAffineTransform {
        CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
    }

    private static func rounded(_ rect: CGRect, radius: Double) -> CIImage {
        CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
            "inputExtent": CIVector(cgRect: rect), "inputRadius": radius,
            "inputColor": CIColor.white
        ])!.outputImage!
    }

    private static func symbol(style: PointerStyle?) -> CIImage? {
        guard style != .hidden, let context = CGContext(data: nil, width: 160, height: 160,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setLineJoin(.round)
        context.setLineWidth(8)
        if style == nil || style == .dot {
            context.setFillColor(CGColor(red: 1, green: 0.32, blue: 0.13, alpha: style == nil ? 0.18 : 0.9))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            context.addEllipse(in: CGRect(x: 6, y: 6, width: 148, height: 148))
        } else {
            context.setFillColor(CGColor(gray: style == .light ? 1 : 0.06, alpha: 1))
            context.setStrokeColor(CGColor(gray: style == .light ? 0.05 : 1, alpha: 1))
            context.addLines(between: [CGPoint(x: 10, y: 150), CGPoint(x: 13, y: 30),
                CGPoint(x: 46, y: 62), CGPoint(x: 72, y: 9), CGPoint(x: 99, y: 22),
                CGPoint(x: 72, y: 74), CGPoint(x: 118, y: 74)])
            context.closePath()
        }
        context.drawPath(using: .fillStroke)
        return context.makeImage().map { CIImage(cgImage: $0) }
    }

    func frame(screen: CIImage, webcam: CIImage?, time: Double) -> CIImage {
        let t = cuts.sourceTime(time)
        let move = camera.value(at: t)
        let scale = content.width / source.width
        let flip = Self.flip(source.height)
        let matrix = orientation.concatenating(flip).concatenating(move).concatenating(flip)
            .scaledForOutput(scale, origin: content.origin)
        var video = screen.transformed(by: matrix).cropped(to: content)
        func draw(_ image: CIImage, point: PointerSample, size: Double, anchor: Double) {
            let pos = CGPoint(x: source.width * point.x, y: source.height * point.y).applying(move)
            let x = content.minX + scale * pos.x
            let y = content.maxY - scale * pos.y
            let transform = CGAffineTransform(a: size / 160, b: 0, c: 0, d: size / 160,
                                              tx: x - size * anchor, ty: y - size * (1 - anchor))
            video = image.transformed(by: transform).composited(over: video).cropped(to: content)
        }
        let unit = min(content.width, content.height) / 1080
        if plan.ripple, let ring, let click = pointer.clicks.latest(through: t, key: { $0.t }), t - click.t < 0.38 {
            draw(ring, point: click, size: unit * (32 + (t - click.t) * 180), anchor: 0.5)
        }
        if let arrow, let point = pointer.position(at: t), !plan.autoHide || t - point.t < 2 {
            draw(arrow, point: point, size: unit * plan.pointerSize * (plan.pointer == .dot ? 23 : 38),
                 anchor: plan.pointer == .dot ? 0.5 : 0.0625)
        }
        if let mask {
            video = video.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputMaskImageKey: mask, kCIInputBackgroundImageKey: background
            ]).cropped(to: canvas)
        }
        if let webcam {
            let diameter = min(canvas.width, canvas.height) * plan.cameraSize
            let margin = diameter * 0.14
            let box = CGRect(x: canvas.width - diameter - margin, y: margin, width: diameter, height: diameter)
            let ratio = diameter / min(webcam.extent.width, webcam.extent.height)
            let photo = webcam.transformed(by: CGAffineTransform(a: ratio, b: 0, c: 0, d: ratio,
                tx: box.midX - webcam.extent.midX * ratio, ty: box.midY - webcam.extent.midY * ratio))
            video = photo.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputMaskImageKey: Self.rounded(box, radius: diameter / 2),
                kCIInputBackgroundImageKey: video
            ]).cropped(to: canvas)
        }
        if plan.captionsVisible, let caption = plan.captions.latest(through: t, key: { $0.span.start }),
           t < caption.span.end, !caption.text.allSatisfy(\.isWhitespace), let text = captionImage(caption.text) {
            let ratio = min(canvas.width * 0.92 / text.extent.width, min(canvas.width, canvas.height) / 1080)
            let cameraClearance = webcamID == nil ? 0 : min(canvas.width, canvas.height) * (plan.cameraSize * 1.14 + 0.025)
            let position = CGAffineTransform(a: ratio, b: 0, c: 0, d: ratio,
                tx: (canvas.width - text.extent.width * ratio) / 2, ty: max(cameraClearance, canvas.height * 0.07))
            video = text.transformed(by: position).composited(over: video)
        }
        return video.cropped(to: canvas)
    }

    private let labels = NSCache<NSString, CIImage>()
    private func captionImage(_ text: String) -> CIImage? {
        if let cached = labels.object(forKey: text as NSString) { return cached }
        let attributes = [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Helvetica-Bold" as CFString, 46, nil),
                          kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 1, alpha: 1)] as [NSAttributedString.Key: Any]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(text.prefix(100)), attributes: attributes))
        let width = Int(ceil(CTLineGetTypographicBounds(line, nil, nil, nil))) + 56
        guard let ctx = CGContext(data: nil, width: width, height: 84, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.8))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: 84), cornerWidth: 17, cornerHeight: 17, transform: nil))
        ctx.fillPath()
        ctx.textPosition = CGPoint(x: 28, y: 26)
        CTLineDraw(line, ctx)
        guard let result = ctx.makeImage().map({ CIImage(cgImage: $0) }) else { return nil }
        labels.countLimit = 12
        labels.setObject(result, forKey: text as NSString)
        return result
    }
}

private extension CGAffineTransform {
    func scaledForOutput(_ scale: Double, origin: CGPoint) -> Self {
        concatenating(Self(scaleX: scale, y: scale)).concatenating(Self(translationX: origin.x, y: origin.y))
    }
}

final class PantoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let space = CGColorSpaceCreateDeviceRGB()
    var sourcePixelBufferAttributes: [String: any Sendable]? { requiredPixelBufferAttributesForRenderContext }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        autoreleasepool {
            guard let scene = request.videoCompositionInstruction as? SceneInstruction,
                  let screen = request.sourceFrame(byTrackID: scene.screenID),
                  let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: RendererError.noVideoTrack)
                return
            }
            let webcam = scene.webcamID.flatMap { request.sourceFrame(byTrackID: $0) }.map { CIImage(cvPixelBuffer: $0) }
            let image = scene.frame(screen: CIImage(cvPixelBuffer: screen), webcam: webcam, time: request.compositionTime.seconds)
            context.render(image, to: output, bounds: scene.canvas, colorSpace: space)
            request.finish(withComposedVideoFrame: output)
        }
    }
}
