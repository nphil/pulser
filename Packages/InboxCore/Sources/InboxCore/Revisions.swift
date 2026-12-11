import Foundation

/// What the store holds for one logical id (`topic` + `sequence_id`, or the event id): the newest revision, or a tombstone.
public struct StoredRevision: Sendable, Equatable {
    public var eventId: String
    /// Event time of the newest revision; of the delete when `deleted`.
    public var time: Int
    public var seq: Int?
    public var deleted: Bool
    public var read: Bool

    public init(eventId: String, time: Int, seq: Int? = nil, deleted: Bool = false, read: Bool = false) {
        self.eventId = eventId; self.time = time; self.seq = seq; self.deleted = deleted; self.read = read
    }
}

public enum IgnoreReason: String, Sendable, Equatable {
    /// The same event id is already the newest revision.
    case duplicate
    /// A newer revision is already held.
    case stale
    /// A delete at the same time or later is held: an older revision never brings a message back.
    case deletedLater
    /// A clear or delete with nothing to act on.
    case noTarget
    /// A clear that changes nothing (already read, or older than the held revision).
    case noEffect
}

public enum RevisionAction: Sendable, Equatable {
    case insert
    /// A newer revision of a held message: content replaced, unread again.
    case replace
    /// A revision newer than the delete that removed the message.
    case revive
    /// Remove the message but keep a marker so older revisions cannot bring it back.
    case tombstone
    case markRead
    case ignore(IgnoreReason)
}

/// The revision rules of PLAN 5.3: the newest revision wins by event time; an older revision never overwrites a newer one
/// and never revives a deleted message. Pure: the store performs what this returns.
public enum RevisionPolicy {
    public static func decide(current: StoredRevision?, incoming: InboxEvent) -> RevisionAction {
        switch incoming.kind {
        case .message: decideMessage(current: current, incoming: incoming)
        case .delete: decideDelete(current: current, incoming: incoming)
        case .clear: decideClear(current: current, incoming: incoming)
        }
    }

    private static func decideMessage(current: StoredRevision?, incoming: InboxEvent) -> RevisionAction {
        guard let current else { return .insert }
        if current.deleted {
            return incoming.time > current.time ? .revive : .ignore(.deletedLater)
        }
        if current.eventId == incoming.eventId { return .ignore(.duplicate) }
        if incoming.time != current.time { return incoming.time > current.time ? .replace : .ignore(.stale) }
        // Same second, different event: the relay sequence orders them when both have one; otherwise the one that arrives
        // last is taken, because losing a live update is worse than a replay briefly flipping two same-second revisions.
        if let a = incoming.seq, let b = current.seq { return a > b ? .replace : .ignore(.stale) }
        return .replace
    }

    private static func decideDelete(current: StoredRevision?, incoming: InboxEvent) -> RevisionAction {
        guard let current else { return .tombstone }
        if current.deleted { return incoming.time > current.time ? .tombstone : .ignore(.duplicate) }
        // A revision published after the delete survives it.
        return incoming.time >= current.time ? .tombstone : .ignore(.stale)
    }

    private static func decideClear(current: StoredRevision?, incoming: InboxEvent) -> RevisionAction {
        guard let current, !current.deleted else { return .ignore(.noTarget) }
        guard incoming.time >= current.time, !current.read else { return .ignore(.noEffect) }
        return .markRead
    }
}
