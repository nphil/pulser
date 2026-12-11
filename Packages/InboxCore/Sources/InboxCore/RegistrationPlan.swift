import Foundation

/// One channel's local rule settings, the input of the table the relay and the extension both enforce.
public struct ChannelRuleInput: Sendable, Equatable {
    public var topic: String
    public var muteUntil: Int?
    /// Priority (1...5) to entry.
    public var overrides: [Int: RuleEntry]

    public init(topic: String, muteUntil: Int? = nil, overrides: [Int: RuleEntry] = [:]) {
        self.topic = topic; self.muteUntil = muteUntil; self.overrides = overrides
    }
}

public enum RulesBuilder {
    /// The table that goes to the relay (registration) and into `Snapshot/channels.json` (extension): the phone-wide
    /// defaults plus each channel's mute and overrides. A mute that has ended is left out. A channel with nothing set is
    /// left out.
    public static func table(defaults: [String: RuleEntry], channels: [ChannelRuleInput], now: Int) -> RuleTable {
        var topics: [String: TopicRules] = [:]
        for c in channels {
            let mute = c.muteUntil.flatMap { $0 > now ? $0 : nil }
            let priorities = Dictionary(
                uniqueKeysWithValues: c.overrides.filter { (1...5).contains($0.key) }.map { (String($0.key), $0.value) })
            guard mute != nil || !priorities.isEmpty else { continue }
            topics[c.topic] = TopicRules(muteUntil: mute, priorities: priorities.isEmpty ? nil : priorities)
        }
        return RuleTable(version: 1, defaults: defaults, topics: topics)
    }
}

/// The registration the relay holds, as the phone remembers it (`docs/GATEWAY-API.md` section 2).
public struct RegistrationState: Codable, Sendable, Equatable {
    /// Rising revision last used.
    public var revision: Int
    /// Fingerprint of the last body the relay applied.
    public var fingerprint: String?
    /// Unix seconds of that.
    public var registeredAt: Int?

    public init(revision: Int = 0, fingerprint: String? = nil, registeredAt: Int? = nil) {
        self.revision = revision; self.fingerprint = fingerprint; self.registeredAt = registeredAt
    }
}

public enum RegistrationPlan {
    /// The phone re-reports itself at least this often.
    public static let refreshAfter = 12 * 3600

    public enum Decision: Sendable, Equatable {
        /// Nothing changed and it is recent.
        case upToDate
        /// Something changed but the relay cannot be reached: queued, shown as waiting.
        case queue
        case send
    }

    /// Hash of the body with the revision zeroed: equal bodies have equal fingerprints whatever revision they went with.
    public static func fingerprint(_ registration: DeviceRegistration) -> String {
        var copy = registration
        copy.revision = 0
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return Hashing.sha256Hex(String(decoding: (try? encoder.encode(copy)) ?? Data(), as: UTF8.self))
    }

    /// A change (token, permission, rules, channels, key, address) always goes out; an unchanged one is repeated every 12 h.
    public static func decide(state: RegistrationState, fingerprint: String, now: Int, home: Bool, force: Bool) -> Decision {
        let changed = fingerprint != state.fingerprint
        let stale = now - (state.registeredAt ?? 0) > refreshAfter
        guard changed || force || stale else { return .upToDate }
        return home ? .send : .queue
    }

    /// Whether a change is waiting to reach the relay.
    public static func isPending(state: RegistrationState, fingerprint: String) -> Bool { fingerprint != state.fingerprint }
}
