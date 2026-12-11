import Foundation
import Security

/// Placeholder for code compiled into both the app and the extension (App Group protocol, composer; PLAN 5.1).
enum SharedInfo {
    static let protocolVersion = 1
}

/// What the extension found when a push arrived (the WP0.3 probe; PLAN 5.3 file `Events/probe-<time>.json`).
struct ProbeFinding: Codable, Sendable {
    var time: Date
    var keychainFound: Bool
    var appGroupFileFound: Bool
    var challengesEqual: Bool
    var avatarRead: Bool
    var styleApplied: Bool
    var note: String
}

/// App Group files and the shared keychain item used by the probe. Same layout as PLAN 5.3.
enum ProbeStore {
    /// The App Group id arrives through the Info.plist (from Config/Brand.xcconfig).
    static var groupID: String { Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? "" }

    static func groupURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static func directory(_ name: String, create: Bool = false) -> URL? {
        guard let dir = groupURL()?.appendingPathComponent(name, isDirectory: true) else { return nil }
        if create { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        return dir
    }

    static func write(_ data: Data, to name: String, in folder: String) throws {
        guard let dir = directory(folder, create: true) else { throw CocoaError(.fileNoSuchFile) }
        try data.write(to: dir.appendingPathComponent(name),
                       options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read(_ name: String, in folder: String) -> Data? {
        directory(folder).flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }
    }

    // MARK: keychain (the default access group is the first entry of the target's entitlement: the shared one)

    private static func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "probe", kSecAttrAccount as String: "challenge"]
    }

    static func writeChallenge(_ value: String) -> OSStatus {
        SecItemDelete(query() as CFDictionary)
        var item = query()
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil)
    }

    static func readChallenge() -> String? {
        var item = query()
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
