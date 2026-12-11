import Foundation

/// Identifiers shared with the relay (`docs/GATEWAY-API.md` section 3; vectors in `Tests/Vectors/ids.json`).
public enum Identifiers {
    /// ntfy `sequence_id` when present, else the event id.
    public static func logicalId(id: String, sequenceId: String?) -> String {
        if let sequenceId, !sequenceId.isEmpty { return sequenceId }
        return id
    }

    /// First 32 hex of SHA-256 of `deviceId \n origin \n topic \n logicalId`: the collapse id and the on-device notification id.
    public static func notificationId(deviceId: String, origin: String, topic: String, logicalId: String) -> String {
        String(Hashing.sha256Hex([deviceId, origin, topic, logicalId].joined(separator: "\n")).prefix(32))
    }

    /// First 16 hex of SHA-256 of `origin \n topic`.
    public static func threadId(origin: String, topic: String) -> String {
        String(Hashing.sha256Hex([origin, topic].joined(separator: "\n")).prefix(16))
    }

    /// `scheme://host[:port]`, lower case, no path and no trailing slash; nil when the text is not an http(s) address.
    public static func origin(of address: String) -> String? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty
        else { return nil }
        let port = parts.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }
}
