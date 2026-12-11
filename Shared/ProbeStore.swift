import Foundation
import Security

/// What the extension found when a push arrived (the Debug screen's "last push"; PLAN 5.3 file `Events/probe-<time>.json`).
struct ProbeFinding: Codable, Sendable {
    var time: Date
    var keychainFound: Bool
    var appGroupFileFound: Bool
    var challengesEqual: Bool
    var avatarRead: Bool
    var styleApplied: Bool
    var note: String
    /// Whether the seal opened; nil in files written by the WP0.3 probe build.
    var opened: Bool?
}

/// The WP0.3 probe's shared-keychain challenge, kept for the Debug screen.
enum ProbeStore {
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
