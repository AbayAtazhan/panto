import Foundation
import CryptoKit
import CoreGraphics

struct Span: Codable, Equatable {
    var start: Double
    var end: Double
    var length: Double { end - start }
}

struct CutList {
    let keep: [Span]
    let length: Double

    init(duration: Double, cuts: [Span]) {
        var next = 0.0
        var kept: [Span] = []
        for cut in cuts.sorted(by: { $0.start < $1.start }) where cut.end > cut.start {
            let start = min(duration, max(0, cut.start))
            if start > next { kept.append(Span(start: next, end: start)) }
            next = max(next, cut.end)
        }
        if next < duration { kept.append(Span(start: next, end: duration)) }
        keep = kept.filter { $0.length >= 1.0 / 600 }
        length = keep.reduce(0) { $0 + $1.length }
    }

    func sourceTime(_ time: Double) -> Double {
        var remaining = max(0, time)
        for span in keep {
            if remaining < span.length - 0.000001 { return span.start + remaining }
            remaining -= span.length
        }
        return keep.last?.end ?? 0
    }

    func outputTime(_ source: Double) -> Double {
        keep.reduce(0) { $0 + min($1.length, max(0, source - $1.start)) }
    }
}

enum ExportPreset: String, Codable, CaseIterable {
    case original = "Original"
    case landscape = "Bilibili · 1920 × 1080"
    case portrait = "Douyin · 1080 × 1920"
    case social = "Xiaohongshu · 1080 × 1440"
    case square = "Square · 1080 × 1080"

    /// Raw values are stored in saved projects, so labels are separate.
    var title: String {
        switch self {
        case .original, .square: return rawValue
        case .landscape: return "YouTube · 1920 × 1080"
        case .portrait: return "TikTok, Reels · 1080 × 1920"
        case .social: return "Portrait 3:4 · 1080 × 1440"
        }
    }

    func size(for source: CGSize) -> CGSize {
        switch self {
        case .original:
            return CGSize(width: ceil(source.width / 2) * 2, height: ceil(source.height / 2) * 2)
        case .landscape: return CGSize(width: 1920, height: 1080)
        case .portrait: return CGSize(width: 1080, height: 1920)
        case .social: return CGSize(width: 1080, height: 1440)
        case .square: return CGSize(width: 1080, height: 1080)
        }
    }
}

enum Backdrop: String, Codable, CaseIterable {
    case graphite = "Graphite", dusk = "Dusk", ocean = "Ocean", paper = "Paper"
}

enum PointerStyle: String, Codable, CaseIterable {
    case dark = "Black arrow", light = "White arrow", dot = "Spotlight", hidden = "Hidden"
}

struct Caption: Equatable, Codable {
    var span: Span
    var text: String
}

enum MotionProfile: String, Codable, CaseIterable {
    case off = "Off", natural = "Natural", snappy = "Snappy"
    var blend: Double {
        switch self {
        case .off: return 1
        case .natural: return 1 - exp(-1.0 / 6)
        case .snappy: return 1 - exp(-1.0 / 2.4)
        }
    }
}

struct EditPlan: Codable, Equatable {
    var shots: [ZoomShot]
    var zoom: Double
    var cuts: [Span] = []
    var preset = ExportPreset.original
    var background = Backdrop.graphite
    var inset = 0.0
    var corner = 0.0
    var shadow = true
    var pointer = PointerStyle.dark
    var pointerSize = 1.3
    var smoothing = true
    // Optional fields allow projects saved by the preview build to reopen.
    var motionProfile: MotionProfile?
    var ducking: Bool?
    var autoHide = true
    var ripple = true
    var cameraVisible = true
    var cameraSize = 0.22
    var captions: [Caption] = []
    var captionsVisible = true
}

struct PointerSample: Codable, Equatable {
    var t: Double
    var x: Double
    var y: Double
    var visible: Bool = true
    var click: Bool = false
}

struct RecordingMetadata: Codable {
    var path: [PointerSample] = []
    var cameraFile: String?
    var cameraOffset: Double = 0

    func cameraURL(for source: URL) -> URL? {
        guard let cameraFile, !cameraFile.contains("/"), cameraFile.hasSuffix(".mov") else { return nil }
        return source.deletingLastPathComponent().appendingPathComponent(cameraFile)
    }
}

// Separate the large, immutable motion track from lightweight autosaves.
struct ProjectStore {
    struct Document: Codable {
        let source: URL
        let bytes: Int
        let modified: Date
        let edits: EditPlan
        let position: Double
        let hasMotionFile: Bool
    }

    let directory: URL
    static let shared = ProjectStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Panto/Projects", isDirectory: true))

    func file(for source: URL, ext: String = "json") -> URL {
        let path = source.standardizedFileURL.resolvingSymlinksInPath().path
        let hash = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash).appendingPathExtension(ext)
    }

    func save(source: URL, edits: EditPlan, position: Double, metadata: RecordingMetadata?) throws {
        let info = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let motion = file(for: source, ext: "motion")
        if let metadata {
            try PropertyListEncoder().encode(metadata).write(to: motion, options: .atomic)
        }
        let document = Document(source: source, bytes: info.fileSize ?? 0, modified: info.contentModificationDate ?? .distantPast,
                                edits: edits, position: position, hasMotionFile: FileManager.default.fileExists(atPath: motion.path))
        try JSONEncoder().encode(document).write(to: file(for: source), options: .atomic)
    }

    func load(_ source: URL) throws -> (Document, RecordingMetadata)? {
        let url = file(for: source)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        let info = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        // Restoring a backup or syncing a folder can change the date of an identical
        // file. Only a different size means the edits belong to another recording.
        guard document.bytes == info.fileSize else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let metadata = document.hasMotionFile
            ? try PropertyListDecoder().decode(RecordingMetadata.self, from: Data(contentsOf: file(for: source, ext: "motion")))
            : RecordingMetadata()
        return (document, metadata)
    }
}

extension ProjectStore {
    struct Opened {
        var saved: (Document, RecordingMetadata)?
        var setAside = false
    }

    /// Unreadable or mismatched edits must never block the video itself. Move them
    /// aside instead of overwriting them with the next autosave.
    func open(_ source: URL) async throws -> Opened {
        guard try source.checkResourceIsReachable() else { throw CocoaError(.fileReadNoSuchFile) }
        do {
            return Opened(saved: try load(source))
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            for ext in ["json", "motion"] {
                let current = file(for: source, ext: ext)
                guard FileManager.default.fileExists(atPath: current.path) else { continue }
                try FileManager.default.moveItem(at: current, to: current.appendingPathExtension("backup-\(stamp)"))
            }
            return Opened(setAside: true)
        }
    }
}
