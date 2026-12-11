import Foundation

/// A level a rule may name; `none` means "do not push".
public enum RuleLevel: String, Codable, Sendable, Equatable {
    case none, passive, active, timeSensitive, critical
}

/// The level an alert is shown at, lowest to highest.
public enum AlertLevel: String, Codable, Sendable, Equatable, Comparable {
    case passive, active, timeSensitive, critical

    var rank: Int {
        switch self {
        case .passive: 0
        case .active: 1
        case .timeSensitive: 2
        case .critical: 3
        }
    }

    public static func < (a: AlertLevel, b: AlertLevel) -> Bool { a.rank < b.rank }
}

extension RuleLevel {
    /// `nil` for `none`.
    public var alertLevel: AlertLevel? { AlertLevel(rawValue: rawValue) }
}

public struct RuleEntry: Codable, Sendable, Equatable {
    public var level: RuleLevel
    public var sound: String?

    public init(level: RuleLevel, sound: String?) {
        self.level = level
        self.sound = sound
    }

    private enum CodingKeys: String, CodingKey { case level, sound }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = try c.decode(RuleLevel.self, forKey: .level)
        sound = try c.decodeIfPresent(String.self, forKey: .sound)
    }

    /// `sound` is written even when null: the contract spells it out.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(level, forKey: .level)
        try c.encode(sound, forKey: .sound)
    }
}

public struct TopicRules: Codable, Sendable, Equatable {
    public var muteUntil: Int?
    public var priorities: [String: RuleEntry]?

    public init(muteUntil: Int? = nil, priorities: [String: RuleEntry]? = nil) {
        self.muteUntil = muteUntil
        self.priorities = priorities
    }

    private enum CodingKeys: String, CodingKey { case muteUntil, priorities }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(muteUntil, forKey: .muteUntil)
        try c.encodeIfPresent(priorities, forKey: .priorities)
    }
}

/// The one rule table used by the relay, the extension and the app (`docs/GATEWAY-API.md` section 5).
public struct RuleTable: Codable, Sendable, Equatable {
    public var version: Int
    public var defaults: [String: RuleEntry]
    public var topics: [String: TopicRules]

    public init(version: Int = 1, defaults: [String: RuleEntry] = [:], topics: [String: TopicRules] = [:]) {
        self.version = version
        self.defaults = defaults
        self.topics = topics
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        defaults = try c.decodeIfPresent([String: RuleEntry].self, forKey: .defaults) ?? [:]
        topics = try c.decodeIfPresent([String: TopicRules].self, forKey: .topics) ?? [:]
    }

    /// Built-in defaults: 1, 2 passive and silent; 3 active; 4 time sensitive; 5 time sensitive with the urgent sound.
    public static let builtIn: [String: RuleEntry] = [
        "1": RuleEntry(level: .passive, sound: nil),
        "2": RuleEntry(level: .passive, sound: nil),
        "3": RuleEntry(level: .active, sound: "default"),
        "4": RuleEntry(level: .timeSensitive, sound: "default"),
        "5": RuleEntry(level: .timeSensitive, sound: "urgent"),
    ]

    /// The table a fresh phone registers: every built-in default written out, no channel overrides.
    public static let standard = RuleTable(version: 1, defaults: builtIn, topics: [:])

    /// A priority outside 1...5, or none, counts as 3.
    public static func normalisedPriority(_ raw: Int?) -> Int {
        guard let raw, (1...5).contains(raw) else { return 3 }
        return raw
    }

    /// Channel override, else phone default, else built-in.
    public func entry(topic: String, priority: Int?) -> RuleEntry {
        let key = String(Self.normalisedPriority(priority))
        return topics[topic]?.priorities?[key] ?? defaults[key] ?? Self.builtIn[key]!
    }
}
