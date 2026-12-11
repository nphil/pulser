import Foundation

/// Which priorities of a channel alert at all (the Alert rules sheet, PLAN 6.5).
public enum AlertThreshold: String, CaseIterable, Sendable, Equatable {
    case everything, highAndUrgent, urgentOnly, nothing

    /// The priorities that alert.
    public var alerting: Set<Int> {
        switch self {
        case .everything: [3, 4, 5]
        case .highAndUrgent: [4, 5]
        case .urgentOnly: [5]
        case .nothing: []
        }
    }
}

/// What happens to a message that does not alert.
public enum QuietMode: String, CaseIterable, Sendable, Equatable {
    /// It is delivered without sound or banner and waits in the Notification Centre list.
    case silently
    /// It only arrives in the app.
    case appOnly
}

/// The friendly settings of one channel's alert rules, and the per-priority overrides they stand for. Overrides can only make
/// alerts quieter than the phone's defaults, which the relay enforces.
public struct ChannelAlertRules: Sendable, Equatable {
    public var threshold: AlertThreshold
    public var quiet: QuietMode
    public var breaksThroughFocus: Bool
    public var playsSound: Bool

    public init(threshold: AlertThreshold = .everything, quiet: QuietMode = .silently, breaksThroughFocus: Bool = true, playsSound: Bool = true) {
        self.threshold = threshold; self.quiet = quiet; self.breaksThroughFocus = breaksThroughFocus; self.playsSound = playsSound
    }

    public static let standard = ChannelAlertRules()

    public var overrides: [Int: RuleEntry] {
        var out: [Int: RuleEntry] = [:]
        for priority in Priority.minimum...Priority.maximum {
            let base = RuleTable.builtIn[String(priority)]!
            var entry = base
            if !threshold.alerting.contains(priority) {
                entry = RuleEntry(level: quiet == .silently ? .passive : .none, sound: nil)
            } else {
                if !breaksThroughFocus, entry.level == .timeSensitive { entry.level = .active }
                if !playsSound { entry.sound = nil }
            }
            if entry != base { out[priority] = entry }
        }
        return out
    }

    /// The friendly settings for stored overrides; nil when they were set some other way ("Custom").
    public static func detect(_ overrides: [Int: RuleEntry]) -> ChannelAlertRules? {
        for threshold in AlertThreshold.allCases {
            for quiet in QuietMode.allCases {
                for focus in [true, false] {
                    for sound in [true, false] {
                        let candidate = ChannelAlertRules(threshold: threshold, quiet: quiet, breaksThroughFocus: focus, playsSound: sound)
                        if candidate.overrides == overrides { return candidate }
                    }
                }
            }
        }
        return nil
    }
}
