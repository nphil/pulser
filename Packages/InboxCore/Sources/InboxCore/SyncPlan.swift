import Foundation

/// Which relay sequence numbers the phone holds (PLAN 5.4 step 3). `contiguous` is the highest number such that every number
/// up to it has been received; the journal is read after it and the relay is told it in receipts.
public struct SeqLedger: Codable, Sendable, Equatable {
    public private(set) var contiguous: Int
    /// Numbers received above `contiguous`, waiting for the ones before them.
    public private(set) var pending: Set<Int>

    public init(contiguous: Int = 0, pending: Set<Int> = []) {
        self.contiguous = contiguous; self.pending = pending
        advance()
    }

    public mutating func record(_ seq: Int) {
        guard seq > contiguous else { return }
        pending.insert(seq)
        advance()
    }

    /// The relay no longer holds the numbers up to `seq`: they can never arrive, so stop waiting for them.
    public mutating func skip(to seq: Int) {
        guard seq > contiguous else { return }
        contiguous = seq
        pending = pending.filter { $0 > seq }
        advance()
    }

    private mutating func advance() {
        while pending.remove(contiguous + 1) != nil { contiguous += 1 }
    }
}

public enum JournalPlan {
    /// True when `after` is older than the relay's oldest kept entry: numbers before it were dropped (7 days).
    public static func historyLost(after: Int, oldestSeq: Int?) -> Bool {
        guard let oldestSeq else { return false }
        return after < oldestSeq - 1
    }
}

/// The one ntfy stream (PLAN 5.4 step 4).
public enum StreamPlan {
    /// ntfy keeps messages for 7 days; so does the relay's journal.
    public static let recoveryWindow = 7 * 86400
    /// Replay starts this much before the oldest cursor: ntfy timestamps are whole seconds and a message can be stored
    /// moments after its time. Duplicates are dropped by event id.
    public static let overlap = 60

    public struct Start: Sendable, Equatable {
        /// The `since` value for the single connection (a Unix time).
        public var since: Int
        /// Topics never synced: each is first read with `since=all` on its own.
        public var newTopics: [String]
        /// Topics whose cursor is older than the window: what was between is gone from ntfy.
        public var outOfWindow: [String]
        /// Oldest time ntfy can still replay.
        public var windowStart: Int
    }

    /// `cursors` maps a topic to the newest event time seen on ntfy itself.
    public static func plan(topics: [String], cursors: [String: Int], now: Int) -> Start {
        let windowStart = now - recoveryWindow
        let known = topics.compactMap { cursors[$0] }
        let newTopics = topics.filter { cursors[$0] == nil }
        let oldest = known.min() ?? now
        let since = max(oldest - overlap, windowStart)
        let out = topics.filter { (cursors[$0] ?? Int.max) < windowStart }
        return Start(since: since, newTopics: newTopics, outOfWindow: out, windowStart: windowStart)
    }
}
