import Foundation
import InboxCore

/// Plain settings (nothing secret: tokens live in the keychain).
struct AppSettings: Codable, Equatable, Sendable {
    var ntfyURL = ""
    var relayURL = ""
    var deviceName = ""
    var paired = false
    var channelIconsOnAlerts = true
    /// Messages older than this many days are deleted at launch; 0 keeps everything.
    var retentionDays = 30
    var autoDownload: AutoDownload = .under25MB
    /// "Load files from other sites automatically" (PLAN 5.8, D14): off unless the user turns it on.
    var loadOtherSites = false
    /// From versions before the database: the followed topics, moved into it at the next launch and then cleared.
    var legacyTopics: [String]?

    var ntfyOrigin: String? { Identifiers.origin(of: ntfyURL) }
    var relayOrigin: String? { Identifiers.origin(of: relayURL) }

    init() {}

    init(from decoder: Decoder) throws {
        enum Keys: String, CodingKey {
            case ntfyURL, relayURL, deviceName, paired, channelIconsOnAlerts, retentionDays, autoDownload, loadOtherSites
            case legacyTopics, topics
        }
        let c = try decoder.container(keyedBy: Keys.self)
        ntfyURL = try c.decodeIfPresent(String.self, forKey: .ntfyURL) ?? ""
        relayURL = try c.decodeIfPresent(String.self, forKey: .relayURL) ?? ""
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
        paired = try c.decodeIfPresent(Bool.self, forKey: .paired) ?? false
        channelIconsOnAlerts = try c.decodeIfPresent(Bool.self, forKey: .channelIconsOnAlerts) ?? true
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 30
        autoDownload = try c.decodeIfPresent(AutoDownload.self, forKey: .autoDownload) ?? .under25MB
        loadOtherSites = try c.decodeIfPresent(Bool.self, forKey: .loadOtherSites) ?? false
        // The old file called them `topics`.
        legacyTopics = try c.decodeIfPresent([String].self, forKey: .legacyTopics) ?? c.decodeIfPresent([String].self, forKey: .topics)
    }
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
        try? FileManager.default.removeItem(at: AppFiles.fakeRoot)
        try? FileManager.default.createDirectory(at: AppFiles.fakeRoot, withIntermediateDirectories: true)
        #endif
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "0") (\(info?["CFBundleVersion"] as? String ?? "0"))"
    }
}
