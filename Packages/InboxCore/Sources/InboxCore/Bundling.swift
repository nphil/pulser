import Foundation

/// Runs of one channel (PLAN 6.3): consecutive rows of the same channel fold into one bundle in the inbox.
public enum Bundling {
    /// Index ranges of consecutive items with the same key. `maxRun` splits a longer run (nil = no limit).
    public static func runs<T>(_ items: [T], key: (T) -> String, maxRun: Int? = nil) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        while start < items.count {
            let k = key(items[start])
            var end = start + 1
            while end < items.count, key(items[end]) == k, maxRun.map({ end - start < $0 }) ?? true { end += 1 }
            out.append(start..<end)
            start = end
        }
        return out
    }
}

/// How a day section is named; the view turns it into words.
public enum DayLabel: Sendable, Equatable {
    case today, yesterday
    /// Any other day, as the Unix time of its start.
    case date(Int)
}

public struct DaySection: Sendable, Equatable {
    /// Start of the day, Unix seconds.
    public var dayStart: Int
    public var label: DayLabel
    /// The rows of the day, as indices into the list that was grouped.
    public var range: Range<Int>
}

/// Splits a newest-first list into calendar days.
public enum DaySections {
    public static func group(times: [Int], now: Int, calendar: Calendar) -> [DaySection] {
        let today = Int(calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now))).timeIntervalSince1970)
        let yesterday = Int(calendar.date(byAdding: .day, value: -1, to: Date(timeIntervalSince1970: TimeInterval(today)))?
            .timeIntervalSince1970 ?? TimeInterval(today - 86400))
        var out: [DaySection] = []
        var start = 0
        while start < times.count {
            let day = Int(calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(times[start]))).timeIntervalSince1970)
            var end = start + 1
            while end < times.count,
                  Int(calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(times[end]))).timeIntervalSince1970) == day
            { end += 1 }
            let label: DayLabel = day >= today ? .today : (day == yesterday ? .yesterday : .date(day))
            out.append(DaySection(dayStart: day, label: label, range: start..<end))
            start = end
        }
        return out
    }
}
