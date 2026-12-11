import Foundation
import Security

/// Secrets live only in the shared keychain (PLAN 5.3): device id, sealing keys, relay token, ntfy token.
protocol SecretStore: Sendable {
    func get(_ account: String) -> String?
    @discardableResult func set(_ value: String, for account: String) -> Bool
    func remove(_ account: String)
}

enum Secrets {
    /// Replaced only by UI tests, which run without the keychain group.
    nonisolated(unsafe) static var store: any SecretStore = KeychainSecrets()

    static let deviceId = "deviceId"
    static let relayToken = "relayToken"
    /// The relay the token belongs to: a reinstall presents its old token only to that same relay.
    static let relayOrigin = "relayOrigin"
    static let ntfyToken = "ntfyToken"
    static let currentKeyId = "sealKeyId"
    static func sealKey(_ keyId: String) -> String { "seal.\(keyId)" }
}

/// Keychain items readable after the first unlock, never copied to another device. The access group is left unset on
/// purpose: the default is the first `keychain-access-groups` entry, the shared group (docs/HANDOFF.md).
struct KeychainSecrets: SecretStore {
    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "inbox", kSecAttrAccount as String: account]
    }

    func get(_ account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String, for account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func remove(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}

/// For UI tests only.
final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func get(_ account: String) -> String? { lock.withLock { values[account] } }

    func set(_ value: String, for account: String) -> Bool {
        lock.withLock { values[account] = value }
        return true
    }

    func remove(_ account: String) { lock.withLock { values[account] = nil } }
}

/// For UI tests only: a keychain that refuses every write.
final class FailingSecrets: SecretStore, @unchecked Sendable {
    func get(_ account: String) -> String? { nil }
    func set(_ value: String, for account: String) -> Bool { false }
    func remove(_ account: String) {}
}
