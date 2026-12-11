import Foundation

/// What an event does to the inbox.
public enum EventKind: String, Codable, Sendable, Equatable {
    case message, delete, clear
}

/// Where the phone learned about an event. Only `stream` and `poll` (ntfy itself) move a channel's replay cursor.
public enum EventVia: String, Codable, Sendable, Equatable {
    case push, journal, stream, poll
}

/// One event in the shape the store takes, whichever way it arrived: a push file the extension wrote, a relay journal
/// entry, or a line of ntfy's JSON stream. `message_delete` and `message_clear` are first-class (ntfy publishes them as
/// real events and caches them, so replays contain them).
public struct InboxEvent: Sendable, Equatable {
    public var eventId: String
    public var topic: String
    public var logicalId: String
    public var kind: EventKind
    /// Event time, Unix seconds.
    public var time: Int
    public var expires: Int?
    public var title: String?
    public var message: String?
    public var priority: Int
    public var tags: [String]
    public var click: String?
    public var icon: String?
    public var contentType: String?
    public var actions: [NtfyAction]
    public var attachment: NtfyAttachment?
    /// The level the alert was shown at (pushes and journal) or the local rule table's level (stream).
    public var level: AlertLevel?
    public var late: Bool
    /// The relay shortened the message; the full text is on ntfy.
    public var truncated: Bool
    /// The relay journal sequence number, when the event came with one.
    public var seq: Int?
    public var via: EventVia
    public var notificationId: String
    /// When this phone received it, Unix milliseconds.
    public var receivedAt: Int

    public init(
        eventId: String, topic: String, logicalId: String, kind: EventKind = .message, time: Int, expires: Int? = nil,
        title: String? = nil, message: String? = nil, priority: Int = 3, tags: [String] = [], click: String? = nil,
        icon: String? = nil, contentType: String? = nil, actions: [NtfyAction] = [], attachment: NtfyAttachment? = nil,
        level: AlertLevel? = nil, late: Bool = false, truncated: Bool = false, seq: Int? = nil, via: EventVia = .stream,
        notificationId: String = "", receivedAt: Int = 0
    ) {
        self.eventId = eventId; self.topic = topic; self.logicalId = logicalId; self.kind = kind; self.time = time
        self.expires = expires; self.title = title; self.message = message; self.priority = priority; self.tags = tags
        self.click = click; self.icon = icon; self.contentType = contentType; self.actions = actions
        self.attachment = attachment; self.level = level; self.late = late; self.truncated = truncated; self.seq = seq
        self.via = via; self.notificationId = notificationId; self.receivedAt = receivedAt
    }

    /// A line of ntfy's stream or poll. nil for events the inbox has no use for (`open`, `keepalive`, `poll_request`, unknown
    /// kinds) and for lines without a topic.
    public init?(
        ntfy e: NtfyEvent, origin: String, deviceId: String, via: EventVia, receivedAt: Int, rules: RuleTable? = nil
    ) {
        let kind: EventKind
        switch e.kind {
        case .message: kind = .message
        case .delete: kind = .delete
        case .clear: kind = .clear
        default: return nil
        }
        guard !e.topic.isEmpty, !e.id.isEmpty else { return nil }
        let priority = RuleTable.normalisedPriority(e.priority)
        let logical = e.logicalId
        let level = (rules ?? .standard).entry(topic: e.topic, priority: priority).level.alertLevel ?? .passive
        self.init(
            eventId: e.id, topic: e.topic, logicalId: logical, kind: kind, time: e.time, expires: e.expires,
            title: kind == .message ? Self.nonEmpty(e.title) : nil, message: kind == .message ? Self.nonEmpty(e.message) : nil,
            priority: priority, tags: kind == .message ? (e.tags ?? []) : [], click: Self.nonEmpty(e.click),
            icon: Self.nonEmpty(e.icon), contentType: Self.nonEmpty(e.contentType),
            actions: kind == .message ? (e.actions ?? []) : [], attachment: kind == .message ? e.attachment : nil,
            level: level, via: via,
            notificationId: Identifiers.notificationId(deviceId: deviceId, origin: origin, topic: e.topic, logicalId: logical),
            receivedAt: receivedAt)
    }

    /// The opened content of a push or journal entry.
    public init(sealed s: SealedEvent, seq: Int?, notificationId: String, via: EventVia, receivedAt: Int) {
        let kind: EventKind = switch s.ev {
        case "delete": .delete
        case "clear": .clear
        default: .message
        }
        self.init(
            eventId: s.e, topic: s.t, logicalId: s.l, kind: kind, time: s.ts, expires: s.x,
            title: Self.nonEmpty(s.ti), message: Self.nonEmpty(s.m), priority: s.p, tags: s.tg ?? [], click: Self.nonEmpty(s.cl),
            icon: Self.nonEmpty(s.ic), contentType: Self.nonEmpty(s.ct), actions: s.ac ?? [], attachment: s.at, level: s.lv,
            late: s.la == true, truncated: s.tr == true, seq: seq, via: via, notificationId: notificationId,
            receivedAt: receivedAt)
    }

    /// An `Events/<id>.json` file the extension wrote.
    public init(file: EventFile) {
        self.init(
            sealed: file.event, seq: file.s, notificationId: file.notificationId,
            via: EventVia(rawValue: file.via) ?? .push, receivedAt: file.at)
    }

    private static func nonEmpty(_ s: String?) -> String? { s.flatMap { $0.isEmpty ? nil : $0 } }
}
