import Foundation

/// How long ago a message arrived, as the bucket the view words (PLAN 6.3). The view formats the clock and date cases.
public enum RelativeTime: Sendable, Equatable {
    case now
    case minutes(Int)
    case hours(Int)
    /// Earlier today, beyond the hours window: show the clock time.
    case clock
    case yesterday
    /// Within the last week: show the weekday.
    case weekday
    /// Older: show the date.
    case date

    public static func bucket(time: Int, now: Int, calendar: Calendar) -> RelativeTime {
        let ago = max(0, now - time)
        if ago < 60 { return .now }
        if ago < 3600 { return .minutes(ago / 60) }
        if ago < 6 * 3600 { return .hours(ago / 3600) }
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now)))
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(time)))
        let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        switch days {
        case ...0: return .clock
        case 1: return .yesterday
        case 2...6: return .weekday
        default: return .date
        }
    }
}

/// The calm line under the Inbox title.
public enum InboxSummary {
    public static func line(unread: Int, attention: Int) -> String {
        if unread == 0 { return "All caught up" }
        if attention == 0 { return "\(unread) unread" }
        return "\(unread) unread · \(attention) need attention"
    }
}

/// Priority as a pill: nothing for the normal levels.
public enum PriorityBadge: Sendable, Equatable {
    case urgent, high, low

    public init?(priority: Int) {
        switch Priority.normalised(priority) {
        case 5: self = .urgent
        case 4: self = .high
        case 1, 2: self = .low
        default: return nil
        }
    }

    public var label: String {
        switch self {
        case .urgent: "Urgent"
        case .high: "High"
        case .low: "Low"
        }
    }
}

/// Mute choices of the bell menu.
public enum MuteChoice: Sendable, Equatable {
    case oneHour, untilTomorrow, untilTurnedOn, off

    /// The `muteUntil` to store (Unix seconds); nil unmutes. Tomorrow means 08:00 the next morning.
    public func until(now: Int, calendar: Calendar) -> Int? {
        switch self {
        case .off: return nil
        case .oneHour: return now + 3600
        case .untilTurnedOn: return now + 10 * 365 * 86400
        case .untilTomorrow:
            let start = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now)))
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let morning = calendar.date(byAdding: .hour, value: 8, to: tomorrow) ?? tomorrow
            return Int(morning.timeIntervalSince1970)
        }
    }

    /// A mute that lasts for years is shown as "until turned back on".
    public static func isIndefinite(until: Int, now: Int) -> Bool { until - now > 365 * 86400 }
}

/// A file size in words ("1.2 MB"), decimal units as on iOS.
public enum SizeText {
    public static func format(_ bytes: Int) -> String {
        let units = ["B", "KB", "MB", "GB"]
        var value = Double(max(0, bytes)), unit = 0
        while value >= 1000, unit < units.count - 1 { value /= 1000; unit += 1 }
        if unit == 0 { return "\(Int(value)) B" }
        return String(format: value >= 100 ? "%.0f %@" : "%.1f %@", value, units[unit])
    }
}

/// One measured scroll (Settings > Diagnostics) in words: a verdict and the rate on top, every number below.
public struct ScrollSummary: Sendable, Equatable {
    public var surface: String
    public var seconds: Double
    public var fps: Double
    /// Milliseconds.
    public var p95: Double
    public var p99: Double
    public var worst: Double
    public var hitchFrames: Int
    public var hitchPercent: Double
    /// Frames of 50 ms or more.
    public var severe: Int
    /// The screen's top rate.
    public var hz: Int

    public init(surface: String, seconds: Double, fps: Double, p95: Double, p99: Double, worst: Double, hitchFrames: Int, hitchPercent: Double, severe: Int, hz: Int) {
        self.surface = surface; self.seconds = seconds; self.fps = fps; self.p95 = p95; self.p99 = p99; self.worst = worst
        self.hitchFrames = hitchFrames; self.hitchPercent = hitchPercent; self.severe = severe; self.hz = hz
    }

    /// Smooth: p95 within one frame slot of the screen (8.3 ms at 120 Hz) and no frame of 50 ms. Choppy: a 50 ms frame or p95 over two slots.
    public var verdict: String {
        let slot = 1000 / Double(max(1, hz))
        if severe > 0 || p95 > slot * 2 { return "Choppy" }
        return p95 <= slot * 1.05 ? "Smooth" : "Mostly smooth"
    }

    public var headline: String {
        "\(verdict) · \(Int(fps.rounded())) fps · \(hitchFrames) \(hitchFrames == 1 ? "stutter" : "stutters")"
    }

    public var details: String {
        let numbers = String(format: "%.1f s · p95 %.1f ms · p99 %.1f ms · worst %.1f ms · hitches %.1f %% · severe %d", seconds, p95, p99, worst, hitchPercent, severe)
        return surface.isEmpty ? numbers : surface + " · " + numbers
    }
}
