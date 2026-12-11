import Foundation

/// What an action carries that may be a credential: request headers and body. Kept out of App Group files; the extension
/// stores `[ActionSecret]` (one per action, same order) in the keychain under `ActionSecret.account(eventId:)`.
public struct ActionSecret: Codable, Sendable, Equatable {
    public var headers: [String: String]?
    public var body: String?

    public init(headers: [String: String]? = nil, body: String? = nil) {
        self.headers = headers; self.body = body
    }

    public static func account(eventId: String) -> String { "act." + eventId }
}

extension SealedEvent {
    /// The event as it may be written to a shared file: no action headers or bodies. `secrets` holds them, aligned with
    /// `ac`, and is empty when no action had any.
    public func redactingActionSecrets() -> (event: SealedEvent, secrets: [ActionSecret]) {
        guard let actions = ac else { return (self, []) }
        var copy = self
        var secrets: [ActionSecret] = []
        var any = false
        copy.ac = actions.map { action in
            secrets.append(ActionSecret(headers: action.headers, body: action.body))
            if action.headers != nil || action.body != nil { any = true }
            var plain = action
            plain.headers = nil
            plain.body = nil
            return plain
        }
        return (copy, any ? secrets : [])
    }
}
