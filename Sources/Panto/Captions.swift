import AVFoundation
import Speech
import SwiftUI

enum Captioning {
    enum Failure: LocalizedError {
        case unavailable, denied, noAudio, empty
        var errorDescription: String? {
            switch self {
            case .unavailable: return String(localized: "On-device speech recognition is unavailable for this language.")
            case .denied: return String(localized: "Allow Speech Recognition in System Settings.")
            case .noAudio: return String(localized: "No audio")
            case .empty: return String(localized: "No speech recognized.")
            }
        }
    }

    static func generate(source: URL, language: String, trackIndex: Int, progress: @escaping @MainActor (Double) -> Void) async throws -> [Caption] {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard tracks.indices.contains(trackIndex) else { throw Failure.noAudio }
        let track = tracks[trackIndex]
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
              recognizer.supportsOnDeviceRecognition else { throw Failure.unavailable }
        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard authorization == .authorized else { throw Failure.denied }
        let available = try await track.load(.timeRange)
        let audio = AVMutableComposition()
        guard let target = audio.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure.noAudio
        }
        try target.insertTimeRange(available, of: track, at: .zero)
        var result: [Caption] = []
        let length = available.duration.seconds
        for start in stride(from: 0.0, to: length, by: 48.0) {
            try Task.checkCancellation()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).m4a")
            defer { try? FileManager.default.removeItem(at: url) }
            guard let export = AVAssetExportSession(asset: audio, presetName: AVAssetExportPresetAppleM4A) else {
                throw Failure.noAudio
            }
            export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                duration: CMTime(seconds: min(48, length - start), preferredTimescale: 600))
            try await export.export(to: url, as: .m4a)
            let request = SFSpeechURLRecognitionRequest(url: url)
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = false
            let stream = AsyncThrowingStream<[Caption], Error> { continuation in
                let task = recognizer.recognitionTask(with: request) { response, error in
                    if let response, response.isFinal {
                        let offset = start + available.start.seconds
                        var phrases: [Caption] = []
                        for segment in response.bestTranscription.segments {
                            let time = offset + segment.timestamp
                            let end = time + max(segment.duration, 0.12)
                            if var last = phrases.last, time - last.span.start < 3.2, time - last.span.end < 0.7,
                               last.text.count + segment.substring.count < 44 {
                                last.span.end = end
                                last.text += (language == "zh-CN" ? "" : " ") + segment.substring
                                phrases[phrases.count - 1] = last
                            } else {
                                phrases.append(Caption(span: Span(start: time, end: end), text: segment.substring))
                            }
                        }
                        continuation.yield(phrases)
                        continuation.finish()
                    } else if let error {
                        if (error as NSError).code == 1110 { continuation.finish() }
                        else { continuation.finish(throwing: error) }
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
            for try await phrases in stream { result.append(contentsOf: phrases) }
            try Task.checkCancellation()
            await progress(min(1, (start + 48) / length))
        }
        guard !result.isEmpty else { throw Failure.empty }
        return result
    }
}

struct CaptionControls: View {
    @ObservedObject var model: EditorModel
    @State private var language = ["ru": "ru-RU", "zh": "zh-CN"][Locale.current.language.languageCode?.identifier ?? ""] ?? "en-US"
    @State private var showList = false
    @State private var trackIndex = 0
    @State private var trackCount: Int?

    var body: some View {
        Label("Captions", systemImage: "captions.bubble").font(.headline)
        Picker("Language", selection: $language) {
            Text("中文").tag("zh-CN")
            Text("English").tag("en-US")
            Text("Русский").tag("ru-RU")
        }
        if let trackCount, trackCount > 1 {
            Picker("Audio track", selection: $trackIndex) {
                ForEach(0..<trackCount, id: \.self) { i in Text(String(i + 1)).tag(i) }
            }
        }
        if trackCount == 0 {
            Text("No audio").foregroundStyle(.secondary)
        } else {
            Button("Transcribe on this Mac") { model.transcribe(language: language, trackIndex: trackIndex) }
                .disabled(trackCount == nil)
                .task {
                    guard trackCount == nil else { return }
                    let count = try? await AVURLAsset(url: model.input).loadTracks(withMediaType: .audio).count
                    guard !Task.isCancelled else { return }
                    // Panto writes the microphone after system audio.
                    trackIndex = count == 2 ? 1 : 0
                    trackCount = count ?? 1
                }
        }
        if !model.plan.captions.isEmpty {
            Toggle("Show captions", isOn: $model.plan.captionsVisible)
            Button("Edit captions…") { showList = true }
                .sheet(isPresented: $showList) {
                    VStack {
                        List {
                            ForEach(model.plan.captions.indices, id: \.self) { i in
                                HStack {
                                    Text(model.timecode(model.plan.captions[i].span.start)).monospacedDigit()
                                    TextField("Caption", text: $model.plan.captions[i].text)
                                }
                            }
                        }
                        Button("Done") { showList = false }.keyboardShortcut(.defaultAction)
                    }
                    .padding().frame(width: 570, height: 420)
                }
        }
    }
}
