import SwiftUI
#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
final class UpdateController: ObservableObject {
    static let shared = UpdateController()
    #if canImport(Sparkle)
    private var sparkle: SPUStandardUpdaterController?
    #endif
    @Published var automatic = UserDefaults.standard.bool(forKey: "automaticUpdates") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "automaticUpdates")
            #if canImport(Sparkle)
            sparkle?.updater.automaticallyChecksForUpdates = automatic
            #endif
            if automatic { check(interactive: false) }
        }
    }
    var canNotify: () -> Bool = { true }
    private var checking = false
    private var timer: Timer?

    func start() {
        #if canImport(Sparkle)
        if Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
            let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            controller.updater.automaticallyChecksForUpdates = automatic
            sparkle = controller
            return
        }
        #endif
        check(interactive: false)
        timer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(interactive: false) }
        }
    }

    func check(interactive: Bool) {
        guard interactive || automatic else { return }
        #if canImport(Sparkle)
        if let sparkle {
            if interactive { sparkle.checkForUpdates(nil) }
            return
        }
        #endif
        guard !checking, let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        let defaults = UserDefaults.standard
        if !interactive, Date().timeIntervalSince1970 - defaults.double(forKey: "lastUpdateCheck") < 86400 { return }
        checking = true
        Task {
            defer { checking = false }
            let alert = NSAlert()
            do {
                let endpoint = URL(string: "https://api.github.com/repos/AbayAtazhan/panto/releases/latest")!
                let (data, response) = try await URLSession.shared.data(from: endpoint)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = release["tag_name"] as? String,
                      tag.range(of: #"^v?\d+\.\d+\.\d+$"#, options: .regularExpression) != nil else {
                    throw URLError(.badServerResponse)
                }
                defaults.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
                let available = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if available.compare(version, options: .numeric) == .orderedDescending {
                    guard interactive || (automatic && canNotify()) else { return }
                    alert.messageText = String(localized: "A new version is available")
                    alert.informativeText = "Panto \(version) → \(available)"
                    alert.addButton(withTitle: String(localized: "View release"))
                    alert.addButton(withTitle: String(localized: "Later"))
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(URL(string: "https://github.com/AbayAtazhan/panto/releases/latest")!)
                    }
                    return
                }
                guard interactive else { return }
                alert.messageText = String(localized: "Panto is up to date.")
            } catch {
                guard interactive else { return }
                alert.messageText = error.localizedDescription
            }
            alert.runModal()
        }
    }
}

struct UpdateCommands: View {
    @ObservedObject var updates = UpdateController.shared
    var body: some View {
        Button("Check for Updates…") { updates.check(interactive: true) }
        Toggle("Check automatically", isOn: $updates.automatic)
    }
}
