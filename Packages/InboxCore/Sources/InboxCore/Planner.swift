import Foundation

public struct PlanEvent: Codable, Sendable, Equatable {
    public var topic: String
    public var time: Int
    public var priority: Int?
    public var expires: Int?

    public init(topic: String, time: Int, priority: Int? = nil, expires: Int? = nil) {
        self.topic = topic
        self.time = time
        self.priority = priority
        self.expires = expires
    }
}

/// What the phone reports it may do.
public struct Permissions: Codable, Sendable, Equatable {
    public var alerts: Bool
    public var timeSensitive: Bool
    public var criticalEntitlement: Bool
    public var critical: Bool

    public init(alerts: Bool, timeSensitive: Bool, criticalEntitlement: Bool = false, critical: Bool = false) {
        self.alerts = alerts
        self.timeSensitive = timeSensitive
        self.criticalEntitlement = criticalEntitlement
        self.critical = critical
    }
}

public struct PlanConfig: Codable, Sendable, Equatable {
    public var lateAfterSec: Int
    public var skipAfterSec: Int
    public var maxExpirySec: Int

    public static let standard = PlanConfig(lateAfterSec: 900, skipAfterSec: 43200, maxExpirySec: 86400)

    public init(lateAfterSec: Int = 900, skipAfterSec: Int = 43200, maxExpirySec: Int = 86400) {
        self.lateAfterSec = lateAfterSec
        self.skipAfterSec = skipAfterSec
        self.maxExpirySec = maxExpirySec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lateAfterSec = try c.decodeIfPresent(Int.self, forKey: .lateAfterSec) ?? 900
        skipAfterSec = try c.decodeIfPresent(Int.self, forKey: .skipAfterSec) ?? 43200
        maxExpirySec = try c.decodeIfPresent(Int.self, forKey: .maxExpirySec) ?? 86400
    }
}

public enum PlanDecision: Sendable, Equatable {
    case hold(reason: String)
    case push(level: AlertLevel, sound: String?, late: Bool, expires: Int)
}

/// Mirror of the relay's planner (`docs/GATEWAY-API.md` section 5; vectors in `Tests/Vectors/planner.json`). The relay
/// decides what is pushed; the app uses this to show what a rule change would do.
public enum Planner {
    /// `now` is in milliseconds, event times in seconds.
    public static func plan(
        event: PlanEvent, rules: RuleTable, permissions: Permissions, now: Int, config: PlanConfig = .standard
    ) -> PlanDecision {
        guard permissions.alerts else { return .hold(reason: "disabled") }
        let nowSec = Int((Double(now) / 1000).rounded(.down))
        if let expires = event.expires, expires <= nowSec { return .hold(reason: "expired") }
        let age = nowSec - event.time
        if age > config.skipAfterSec { return .hold(reason: "stale") }
        if let mute = rules.topics[event.topic]?.muteUntil, mute > nowSec { return .hold(reason: "muted") }
        let entry = rules.entry(topic: event.topic, priority: event.priority)
        guard var level = entry.level.alertLevel else { return .hold(reason: "rule") }
        if level == .critical, !(permissions.criticalEntitlement && permissions.critical) { level = .timeSensitive }
        if level == .timeSensitive, !permissions.timeSensitive { level = .active }
        var sound = entry.sound
        if let name = sound, !isSafeSoundName(name) { sound = "default" }
        let late = age > config.lateAfterSec
        if late {
            level = .passive
            sound = nil
        }
        if level == .passive { sound = nil }
        let expires = min(event.expires ?? Int.max, nowSec + config.maxExpirySec)
        return .push(level: level, sound: sound, late: late, expires: expires)
    }

    static func isSafeSoundName(_ name: String) -> Bool {
        guard (1...64).contains(name.utf8.count) else { return false }
        return name.utf8.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x2E || b == 0x5F || b == 0x2D
        }
    }
}
