import Foundation
import GRDB
import InboxCore

extension InboxStore {
    static let rowSelect = """
        SELECT m.id, m.channelId, c.topic, c.name AS channelName, c.icon AS channelIcon, c.hue, m.logicalId, m.eventId,
            m.notificationId, m.time, m.title, m.body, m.priority, m.tags, m.level, m.truncated, m.late, m.readAt, m.seq,
            m.receivedAt, (m.actions IS NOT NULL) AS hasActions, m.attName, m.attType, m.attSize, m.attExpires, m.attUrl,
            m.attState, m.attPath, m.attBytes, m.attError
        FROM message m JOIN channel c ON c.id = m.channelId
        """

    static func page(_ db: Database, filter: InboxFilter, channel: Int64?, after: PageCursor?, limit: Int) throws -> MessagePage {
        var sql = Self.rowSelect + " WHERE m.deleted = 0" + filter.sql
        var args: [DatabaseValueConvertible?] = []
        if let channel { sql += " AND m.channelId = ?"; args.append(channel) }
        if let after {
            sql += " AND (m.time < ? OR (m.time = ? AND m.id < ?))"
            args.append(contentsOf: [after.time, after.time, after.id] as [DatabaseValueConvertible?])
        }
        sql += " ORDER BY m.time DESC, m.id DESC LIMIT ?"
        args.append(limit + 1)
        var rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).map(MessageRow.init(row:))
        var next: PageCursor?
        if rows.count > limit {
            rows.removeLast()
            next = rows.last.map { PageCursor(time: $0.time, id: $0.id) }
        }
        return MessagePage(rows: rows, next: next)
    }

    static func unreadCount(_ db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message WHERE deleted = 0 AND readAt IS NULL") ?? 0
    }

    /// Newest messages first. Pass the previous page's `next` for the page after it.
    public func inboxPage(filter: InboxFilter = .all, after: PageCursor? = nil, limit: Int = 50) throws -> MessagePage {
        try writer.read { try Self.page($0, filter: filter, channel: nil, after: after, limit: limit) }
    }

    public func channelPage(channel: Int64, filter: InboxFilter = .all, after: PageCursor? = nil, limit: Int = 50) throws -> MessagePage {
        try writer.read { try Self.page($0, filter: filter, channel: channel, after: after, limit: limit) }
    }

    /// Words typed so far match as prefixes (`bac` finds "backup"). Best match first.
    public func search(_ text: String, channel: Int64? = nil, limit: Int = 100) throws -> [MessageRow] {
        guard let pattern = FTS5Pattern(matchingAllPrefixesIn: text) else { return [] }
        return try writer.read { db in
            var sql = """
                \(Self.rowSelect.replacingOccurrences(of: "FROM message m JOIN channel c ON c.id = m.channelId", with: """
                FROM message_fts JOIN message m ON m.id = message_fts.rowid JOIN channel c ON c.id = m.channelId
                """))
                WHERE message_fts MATCH ? AND m.deleted = 0
                """
            var args: [DatabaseValueConvertible?] = [pattern]
            if let channel { sql += " AND m.channelId = ?"; args.append(channel) }
            sql += " ORDER BY rank, m.time DESC LIMIT ?"
            args.append(limit)
            return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).map(MessageRow.init(row:))
        }
    }

    static func attentionCount(_ db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message WHERE deleted = 0 AND readAt IS NULL AND priority >= ?", arguments: [InboxFilter.importantFrom]) ?? 0
    }

    /// Unread messages of priority 4 and 5: what "need attention" counts.
    public func attentionCount() throws -> Int { try writer.read { try Self.attentionCount($0) } }

    public func unreadCount() throws -> Int { try writer.read { try Self.unreadCount($0) } }

    /// Notification ids of unread messages, for the extension's snapshot (it clears these when the app opens).
    public func unreadNotificationIds(limit: Int = 500) throws -> [String] {
        try writer.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT notificationId FROM message WHERE deleted = 0 AND readAt IS NULL AND notificationId != ''
                    ORDER BY time DESC LIMIT ?
                    """, arguments: [limit])
        }
    }

    static let channelSelect = """
        SELECT c.*,
            (SELECT COUNT(*) FROM message m WHERE m.channelId = c.id AND m.deleted = 0 AND m.readAt IS NULL) AS unread,
            (SELECT COUNT(*) FROM message m WHERE m.channelId = c.id AND m.deleted = 0) AS total,
            l.title AS lastTitle, l.body AS lastBody, l.time AS lastTime, l.priority AS lastPriority
        FROM channel c
        LEFT JOIN message l ON l.id = (
            SELECT id FROM message WHERE channelId = c.id AND deleted = 0 ORDER BY time DESC, id DESC LIMIT 1)
        """

    static func summaries(_ db: Database) throws -> [ChannelSummary] {
        try Row.fetchAll(
            db,
            sql: Self.channelSelect + """

                WHERE c.subscribed = 1 OR l.id IS NOT NULL
                ORDER BY c.pinned DESC, l.time IS NULL, l.time DESC, c.sortOrder, c.topic
                """
        ).map(ChannelSummary.init(row:))
    }

    /// Followed channels and any with messages, pinned first, then by latest activity.
    public func channelSummaries() throws -> [ChannelSummary] { try writer.read { try Self.summaries($0) } }

    /// Every channel row, for building the rules table.
    public func channels() throws -> [ChannelRecord] {
        try writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM channel ORDER BY sortOrder, topic").map(ChannelRecord.init(row:)) }
    }

    public func channel(topic: String) throws -> ChannelRecord? {
        try writer.read { db in try Row.fetchOne(db, sql: "SELECT * FROM channel WHERE topic = ?", arguments: [topic]).map(ChannelRecord.init(row:)) }
    }

    public func channel(id: Int64) throws -> ChannelRecord? {
        try writer.read { db in try Row.fetchOne(db, sql: "SELECT * FROM channel WHERE id = ?", arguments: [id]).map(ChannelRecord.init(row:)) }
    }

    /// Topics the phone follows, in the order they were added.
    public func subscribedTopics() throws -> [String] {
        try writer.read { db in try String.fetchAll(db, sql: "SELECT topic FROM channel WHERE subscribed = 1 ORDER BY addedAt, id") }
    }

    public func cursors() throws -> [String: Int] {
        try writer.read { db in
            Dictionary(
                uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT topic, cursorTime FROM channel WHERE cursorTime IS NOT NULL")
                    .map { ($0["topic"] as String, $0["cursorTime"] as Int) })
        }
    }

    public func message(id: Int64) throws -> MessageDetail? {
        try detail(where: "m.id = ?", argument: id)
    }

    /// For taps on a notification: its event id travels in the notification.
    public func message(eventId: String) throws -> MessageDetail? {
        try detail(where: "m.eventId = ? AND m.deleted = 0", argument: eventId)
    }

    private func detail(where clause: String, argument: DatabaseValueConvertible) throws -> MessageDetail? {
        try writer.read { try Self.detail($0, where: clause, argument: argument) }
    }

    static func detail(_ db: Database, where clause: String, argument: DatabaseValueConvertible) throws -> MessageDetail? {
        do {
            guard let row = try Row.fetchOne(
                db, sql: InboxStore.rowSelect.replacingOccurrences(of: "SELECT m.id,", with: "SELECT m.actions, m.click, m.icon, m.contentType, m.expires, m.via, m.id,")
                    + " WHERE " + clause + " AND m.deleted = 0", arguments: [argument])
            else { return nil }
            let row2 = MessageRow(row: row)
            let actionsText: String? = row["actions"]
            let actions = actionsText.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([NtfyAction].self, from: $0) } ?? []
            let states = try Row.fetchAll(db, sql: "SELECT actionIndex, state, note FROM action_state WHERE messageId = ?", arguments: [row2.id])
            return MessageDetail(
                row: row2, actions: actions, click: row["click"], icon: row["icon"], contentType: row["contentType"],
                expires: row["expires"], via: EventVia(rawValue: row["via"]) ?? .push,
                actionStates: Dictionary(uniqueKeysWithValues: states.map { ($0["actionIndex"] as Int, ActionRunState(state: $0["state"], note: $0["note"])) }))
        }
    }

    // MARK: observation

    /// The first `limit` messages, re-delivered whenever the table changes.
    public func observeInbox(filter: InboxFilter = .all, limit: Int = 50) -> AsyncValueObservation<MessagePage> {
        ValueObservation.tracking { db in try Self.page(db, filter: filter, channel: nil, after: nil, limit: limit) }.values(in: writer)
    }

    public func observeChannelPage(channel: Int64, filter: InboxFilter = .all, limit: Int = 50) -> AsyncValueObservation<MessagePage> {
        ValueObservation.tracking { db in try Self.page(db, filter: filter, channel: channel, after: nil, limit: limit) }.values(in: writer)
    }

    public func observeChannels() -> AsyncValueObservation<[ChannelSummary]> {
        ValueObservation.tracking { db in try Self.summaries(db) }.values(in: writer)
    }

    public func observeUnreadCount() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in try Self.unreadCount(db) }.values(in: writer)
    }

    public func observeAttentionCount() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in try Self.attentionCount(db) }.values(in: writer)
    }

    public func observeMessage(id: Int64) -> AsyncValueObservation<MessageDetail?> {
        ValueObservation.tracking { db in try Self.detail(db, where: "m.id = ?", argument: id) }.values(in: writer)
    }
}
