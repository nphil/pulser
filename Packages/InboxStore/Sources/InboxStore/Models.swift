import Foundation
import GRDB
import InboxCore

/// A file on a message, with where it stands (PLAN 5.8).
public struct AttachmentInfo: Sendable, Equatable {
    public var name: String?
    public var type: String?
    public var size: Int?
    public var expires: Int?
    public var url: String?
    public var state: AttachmentState
    /// Relative to the app's files folder (`Attachments/<event id>/<name>`), set when `state == .ready`.
    public var path: String?
    /// Bytes on disk when ready, bytes so far while downloading.
    public var bytes: Int?
    public var error: String?

    public var attachment: NtfyAttachment { NtfyAttachment(name: name, type: type, size: size, expires: expires, url: url) }
    public var displayName: String { AttachmentRules.displayName(attachment) }
    public var kind: AttachmentKind { AttachmentRules.kind(attachment) }

    init?(row: Row, prefix: String = "") {
        guard let state: String = row[prefix + "attState"] else { return nil }
        name = row[prefix + "attName"]; type = row[prefix + "attType"]; size = row[prefix + "attSize"]
        expires = row[prefix + "attExpires"]; url = row[prefix + "attUrl"]
        self.state = AttachmentState(rawValue: state) ?? .notDownloaded
        path = row[prefix + "attPath"]; bytes = row[prefix + "attBytes"]; error = row[prefix + "attError"]
    }
}

/// One message as a list shows it: plain values, ready to draw.
public struct MessageRow: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var channelId: Int64
    public var topic: String
    /// The channel's own name, else the friendly default for its topic.
    public var channelName: String
    public var channelIcon: String
    public var hue: Int
    public var logicalId: String
    public var eventId: String
    public var notificationId: String
    public var time: Int
    public var title: String?
    public var body: String?
    public var priority: Int
    public var tags: [String]
    public var level: AlertLevel?
    public var truncated: Bool
    public var late: Bool
    public var read: Bool
    public var seq: Int?
    public var receivedAt: Int
    public var hasActions: Bool
    public var attachment: AttachmentInfo?

    init(row: Row) {
        id = row["id"]; channelId = row["channelId"]; topic = row["topic"]
        let name: String? = row["channelName"]
        channelName = name ?? ChannelDefaults.name(topic: row["topic"])
        channelIcon = row["channelIcon"]; hue = row["hue"]; logicalId = row["logicalId"]; eventId = row["eventId"]
        notificationId = row["notificationId"]; time = row["time"]; title = row["title"]; body = row["body"]
        priority = row["priority"]
        let tagText: String? = row["tags"]
        tags = tagText.map { $0.split(separator: ",").map(String.init) } ?? []
        let levelText: String? = row["level"]
        level = levelText.flatMap(AlertLevel.init(rawValue:))
        truncated = row["truncated"]; late = row["late"]
        let readAt: Int? = row["readAt"]
        read = readAt != nil
        seq = row["seq"]; receivedAt = row["receivedAt"]; hasActions = row["hasActions"]
        attachment = AttachmentInfo(row: row)
    }
}

/// A message with everything the detail screen needs.
public struct MessageDetail: Sendable, Equatable {
    public var row: MessageRow
    public var actions: [NtfyAction]
    public var click: String?
    public var icon: String?
    public var contentType: String?
    public var expires: Int?
    public var via: EventVia
    public var actionStates: [Int: ActionRunState]
}

public struct ActionRunState: Sendable, Equatable {
    public var state: String
    public var note: String?
}

/// A page of messages. `next` is nil at the end.
public struct MessagePage: Sendable, Equatable {
    public var rows: [MessageRow]
    public var next: PageCursor?
}

/// Where the next older page starts: keyset paging, so a page never shifts when new messages arrive.
public struct PageCursor: Sendable, Equatable, Hashable {
    public var time: Int
    public var id: Int64

    public init(time: Int, id: Int64) { self.time = time; self.id = id }
}

public enum InboxFilter: String, Sendable, Equatable, CaseIterable {
    case all, unread, important

    /// Priority 4 and 5.
    public static let importantFrom = 4

    var sql: String {
        switch self {
        case .all: ""
        case .unread: " AND m.readAt IS NULL"
        case .important: " AND m.priority >= \(Self.importantFrom)"
        }
    }
}

/// One channel as stored.
public struct ChannelRecord: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var serverId: Int64
    public var topic: String
    public var name: String?
    public var icon: String
    public var hue: Int
    public var pinned: Bool
    public var sortOrder: Int
    public var muteUntil: Int?
    public var sound: String?
    public var showIconOnAlerts: Bool
    public var actionPolicy: String?
    /// Priority (1...5) to the channel's own rule.
    public var priorityRules: [Int: RuleEntry]
    /// Followed: its topic goes to the relay and the stream.
    public var subscribed: Bool
    /// Newest event time seen on ntfy itself; nil until the channel is first synced.
    public var cursorTime: Int?
    /// History before this time may be missing (truncated replay, or older than the recovery window).
    public var historyIncompleteBefore: Int?
    public var addedAt: Int

    public var displayName: String { name ?? ChannelDefaults.name(topic: topic) }

    init(row: Row) {
        id = row["id"]; serverId = row["serverId"]; topic = row["topic"]; name = row["name"]; icon = row["icon"]
        hue = row["hue"]; pinned = row["pinned"]; sortOrder = row["sortOrder"]; muteUntil = row["muteUntil"]
        sound = row["sound"]; showIconOnAlerts = row["showIconOnAlerts"]; actionPolicy = row["actionPolicy"]
        let rules: String? = row["priorityRules"]
        priorityRules = rules.flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([String: RuleEntry].self, from: $0) }
            .map { Dictionary(uniqueKeysWithValues: $0.compactMap { k, v in Int(k).map { ($0, v) } }) } ?? [:]
        subscribed = row["subscribed"]; cursorTime = row["cursorTime"]
        historyIncompleteBefore = row["historyIncompleteBefore"]; addedAt = row["addedAt"]
    }

    public var info: ChannelInfo {
        ChannelInfo(name: displayName, icon: icon, hue: hue, showIconOnAlerts: showIconOnAlerts)
    }

    public var ruleInput: ChannelRuleInput {
        ChannelRuleInput(topic: topic, muteUntil: muteUntil, overrides: priorityRules)
    }
}

/// A row of the channel list: the channel, its unread count and its last message.
public struct ChannelSummary: Sendable, Equatable, Identifiable {
    public var channel: ChannelRecord
    public var unread: Int
    public var total: Int
    public var lastTitle: String?
    public var lastBody: String?
    public var lastTime: Int?
    public var lastPriority: Int?

    public var id: Int64 { channel.id }

    init(row: Row) {
        channel = ChannelRecord(row: row)
        unread = row["unread"]; total = row["total"]
        lastTitle = row["lastTitle"]; lastBody = row["lastBody"]; lastTime = row["lastTime"]; lastPriority = row["lastPriority"]
    }
}

/// Changes to a channel's settings; nil leaves a field alone. For the nullable fields, `.some(nil)` clears.
public struct ChannelEdit: Sendable, Equatable {
    public var name: String??
    public var icon: String?
    public var hue: Int?
    public var pinned: Bool?
    public var sortOrder: Int?
    public var muteUntil: Int??
    public var sound: String??
    public var showIconOnAlerts: Bool?
    public var actionPolicy: String??
    public var priorityRules: [Int: RuleEntry]?

    public init(
        name: String?? = nil, icon: String? = nil, hue: Int? = nil, pinned: Bool? = nil, sortOrder: Int? = nil,
        muteUntil: Int?? = nil, sound: String?? = nil, showIconOnAlerts: Bool? = nil, actionPolicy: String?? = nil,
        priorityRules: [Int: RuleEntry]? = nil
    ) {
        self.name = name; self.icon = icon; self.hue = hue; self.pinned = pinned; self.sortOrder = sortOrder
        self.muteUntil = muteUntil; self.sound = sound; self.showIconOnAlerts = showIconOnAlerts
        self.actionPolicy = actionPolicy; self.priorityRules = priorityRules
    }
}

/// What happened to one event in `apply`.
public struct EventOutcome: Sendable, Equatable {
    public var eventId: String
    public var topic: String
    public var seq: Int?
    public var via: EventVia
    public var action: RevisionAction
    public var messageId: Int64?
    public var time: Int

    public var changedInbox: Bool {
        if case .ignore = action { return false }
        return true
    }
}

public struct ApplyResult: Sendable, Equatable {
    public var outcomes: [EventOutcome] = []
    /// Files of attachments that are no longer wanted (message deleted or replaced): the caller deletes them.
    public var removedPaths: [String] = []
    /// Unread messages after this batch.
    public var unread = 0

    public init() {}

    public func count(_ matches: (RevisionAction) -> Bool) -> Int { outcomes.filter { matches($0.action) }.count }
    public var inserted: Int { count { $0 == .insert } }
    public var replaced: Int { count { $0 == .replace } }
    public var revived: Int { count { $0 == .revive } }
    public var tombstoned: Int { count { $0 == .tombstone } }
    public var cleared: Int { count { $0 == .markRead } }
    public var ignored: Int { count { if case .ignore = $0 { true } else { false } } }
    public var changed: Bool { outcomes.contains { $0.changedInbox } }
    /// Messages that arrived new or changed in content (what an attachment pass looks at).
    public var newMessageIds: [Int64] {
        outcomes.compactMap { o in
            switch o.action {
            case .insert, .replace, .revive: o.messageId
            default: nil
            }
        }
    }
}

public struct OutboxItem: Sendable, Equatable {
    public var id: Int64
    public var kind: String
    public var payload: String
    public var attempts: Int
}

public struct GatewayRecord: Sendable, Equatable {
    public var origin: String
    public var highSeq: Int?
    public var oldestSeq: Int?
    public var lastContactAt: Int?
}

/// A file waiting to be fetched.
public struct AttachmentJob: Sendable, Equatable {
    public var messageId: Int64
    public var eventId: String
    public var topic: String
    public var attachment: NtfyAttachment
    public var state: AttachmentState

    public init(messageId: Int64, eventId: String, topic: String, attachment: NtfyAttachment, state: AttachmentState) {
        self.messageId = messageId; self.eventId = eventId; self.topic = topic; self.attachment = attachment; self.state = state
    }
}
