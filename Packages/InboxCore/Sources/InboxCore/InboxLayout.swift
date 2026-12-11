import Foundation

/// One line of the inbox list inside a day: a card, or the footer of a bundle.
public enum LayoutEntry: Sendable, Equatable {
    /// `index` into the rows that were laid out. `stacked` draws the slivers of the hidden cards under it.
    case card(index: Int, stacked: Bool)
    /// "5 more from Media" (collapsed) or "Show fewer" (open); `anchor` is the index of the bundle's first card.
    case more(anchor: Int, count: Int, expanded: Bool)
}

public struct LayoutDay: Sendable, Equatable {
    public var section: DaySection
    public var entries: [LayoutEntry]
}

/// Day sections with runs of one channel folded into a bundle (PLAN 6.3). Pure: the view only draws what this says.
public enum InboxLayout {
    /// A run shorter than this stays as separate cards.
    public static let minimumBundle = 3

    /// `times`, `channels` and `ids` describe the same newest-first rows. `open` holds the ids of the first card of each
    /// open bundle. Pass `bundling: false` for a single channel's page.
    public static func days(
        times: [Int], channels: [Int64], ids: [Int64], open: Set<Int64>, now: Int, calendar: Calendar, bundling: Bool = true
    ) -> [LayoutDay] {
        DaySections.group(times: times, now: now, calendar: calendar).map { section in
            var entries: [LayoutEntry] = []
            let slice = Array(channels[section.range])
            for run in Bundling.runs(slice, key: { String($0) }) {
                let first = section.range.lowerBound + run.lowerBound
                let count = run.count
                guard bundling, count >= minimumBundle else {
                    for i in 0..<count { entries.append(.card(index: first + i, stacked: false)) }
                    continue
                }
                let isOpen = open.contains(ids[first])
                if isOpen {
                    for i in 0..<count { entries.append(.card(index: first + i, stacked: false)) }
                } else {
                    entries.append(.card(index: first, stacked: true))
                }
                entries.append(.more(anchor: first, count: count - 1, expanded: isOpen))
            }
            return LayoutDay(section: section, entries: entries)
        }
    }
}
