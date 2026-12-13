import AVFoundation

/// AVCapture delivers frames on the same serial queue as the screen writer.
/// The camera is a separate source, so it can be resized or hidden later.
final class Webcam: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "app.panto.webcam")
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private weak var capture: CaptureOutput?
    private var first: CMTime?
    private var last: CMTime?

    init(source: URL, capture: CaptureOutput) throws {
        guard let device = AVCaptureDevice.default(for: .video) else { throw Self.failure }
        let camera = try AVCaptureDeviceInput(device: device)
        let url = FileManager.default.availableURL(source.deletingPathExtension().appendingPathExtension("camera.mov"))
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        self.capture = capture
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        super.init()
        guard writer.canAdd(video), session.canAddInput(camera) else { throw Self.failure }
        session.addInput(camera)
        guard session.canSetSessionPreset(.hd1280x720), session.canAddOutput(output) else { throw Self.failure }
        session.sessionPreset = .hd1280x720
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: capture.queue)
        session.addOutput(output)
        writer.add(video)
        guard writer.startWriting() else { throw writer.error ?? Self.failure }
    }

    static var failure: Error { Recorder.RecorderError.captureFailed(String(localized: "Camera unavailable. Check camera access or turn it off.")) }

    func start() async throws {
        let running = await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                session.startRunning()
                continuation.resume(returning: session.isRunning)
            }
        }
        if !running { throw Self.failure }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let frame = sample.imageBuffer, let capture, let pts = capture.cameraTime(sample.presentationTimeStamp),
              writer.status == .writing, last.map({ $0 < pts }) ?? true else { return }
        if first == nil {
            writer.startSession(atSourceTime: pts)
            first = pts
        }
        if video.isReadyForMoreMediaData {
            if adaptor.append(frame, withPresentationTime: pts) { last = pts }
            else { capture.cameraFailed() }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                output.setSampleBufferDelegate(nil, queue: nil)
                session.stopRunning()
                continuation.resume()
            }
        }
    }

    func finish(start: Double) async -> (String, Double)? {
        guard let first, last != nil, writer.status == .writing else {
            if writer.status == .writing { writer.cancelWriting() }
            return nil
        }
        video.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { return nil }
        return (writer.outputURL.lastPathComponent, max(0, first.seconds - start))
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }
}
