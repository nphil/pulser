import Foundation
import InboxCore

/// Plain settings (nothing secret: tokens live in the keychain).
struct AppSettings: Codable, Equatable, Sendable {
    var ntfyURL = ""
    var relayURL = ""
    var topics: [String] = []
    var rules: RuleTable = .standard
    var deviceName = ""
    var paired = false
    var channelIconsOnAlerts = true
    /// Rising revision of the registration sent to the relay (GATEWAY-API section 2).
    var revision = 0
    var registeredFingerprint: String?
    var registeredAt: Int?
    /// Last contiguous journal sequence held; the journal is read from WP2.3 on, so this stays 0 until then.
    var contiguousSeq = 0

    var ntfyOrigin: String? { Identifiers.origin(of: ntfyURL) }
    var relayOrigin: String? { Identifiers.origin(of: relayURL) }
}

enum SettingsStore {
    private static let key = "settings.v1"

    static func load() -> AppSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }

    static func save(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

enum AppEnvironment {
    /// UI tests launch with `-fakeServer YES`: a fake ntfy and relay answer, and nothing touches the keychain or Apple.
    static var isFake: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "fakeServer")
        #else
        false
        #endif
    }

    /// Fresh state for every fake launch, in folders of the app's own.
    static func prepareFake() {
        #if DEBUG
        Secrets.store = UserDefaults.standard.bool(forKey: "failKeychain") ? FailingSecrets() : MemorySecrets()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fake-group", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        SharedFiles.overrideRoot = root
        SettingsStore.clear()
        try? FileManager.default.removeItem(at: JSONInboxStore.defaultURL)
        #endif
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "0") (\(info?["CFBundleVersion"] as? String ?? "0"))"
    }
}
