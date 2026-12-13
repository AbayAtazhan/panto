import Carbon.HIToolbox
import Foundation

enum TriggerMode: String, CaseIterable, Identifiable {
    case clicks
    case hotkey
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clicks: return "Clicks"
        case .hotkey: return "Hotkey"
        case .both: return "Both"
        }
    }
}

struct HotKeyCombo: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    static let fallback = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_Z),
        modifiers: UInt32(cmdKey | optionKey),
        label: "⌥⌘Z"
    )

    var isValid: Bool { modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 }
}

final class AppSettings: ObservableObject {
    @Published var trigger: TriggerMode {
        didSet { save() }
    }
    @Published var hotKey: HotKeyCombo {
        didSet { save() }
    }
    @Published var zoom: Double {
        didSet { save() }
    }
    @Published var systemAudio: Bool {
        didSet { save() }
    }
    @Published var microphone: Bool {
        didSet { save() }
    }
    enum Controls: String { case notch, floating, menu }
    @Published var controls: Controls {
        didSet { save() }
    }
    @Published var selectedDisplayID: CGDirectDisplayID? {
        didSet { save() }
    }

    @Published var gain = 1.0 { didSet { save() } }
    @Published var editable = true { didSet { save() } }
    @Published var countdownEnabled = true { didSet { save() } }
    @Published var clean = true { didSet { save() } }
    @Published var details = true { didSet { save() } }

    private let defaults: UserDefaults
    private let key = "panto.settings.v2"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            trigger = TriggerMode(rawValue: stored.trigger) ?? .both
            hotKey = HotKeyCombo(keyCode: stored.keyCode, modifiers: stored.modifiers, label: stored.label)
            zoom = min(3, max(1.3, stored.zoom))
            systemAudio = stored.systemAudio
            microphone = stored.microphone ?? true
            controls = (stored.useNotch ?? false) ? .notch : (stored.showHUD ? .floating : .menu)
            selectedDisplayID = stored.displayID
            gain = min(2, max(0.1, stored.gain ?? 1))
            editable = stored.editable ?? true
            countdownEnabled = stored.countdownEnabled ?? true
            clean = stored.clean ?? true
            details = stored.details ?? true
            if !hotKey.isValid {
                hotKey = .fallback
                save()
            }
        } else {
            trigger = .both
            hotKey = .fallback
            zoom = 2.0
            systemAudio = true
            microphone = true
            controls = .notch
            selectedDisplayID = nil
        }
    }

    private struct Stored: Codable {
        var trigger: String
        var keyCode: UInt32
        var modifiers: UInt32
        var label: String
        var zoom: Double
        var systemAudio: Bool
        var microphone: Bool?
        var showHUD: Bool
        var useNotch: Bool?
        var displayID: CGDirectDisplayID?
        var editable: Bool?
        var gain: Double?
        var countdownEnabled: Bool?
        var clean: Bool?
        var details: Bool?
    }

    private func save() {
        let stored = Stored(
            trigger: trigger.rawValue,
            keyCode: hotKey.keyCode,
            modifiers: hotKey.modifiers,
            label: hotKey.label,
            zoom: zoom,
            systemAudio: systemAudio,
            microphone: microphone,
            showHUD: controls == .floating,
            useNotch: controls == .notch,
            displayID: selectedDisplayID,
            editable: editable, gain: gain, countdownEnabled: countdownEnabled, clean: clean, details: details
        )
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: key)
        }
    }
}
