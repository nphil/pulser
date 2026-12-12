import Foundation
import GRDB
import InboxCore

/// The one database behind every screen (PLAN 5.3). All writes go through `apply` or the small mutations below; reads are
/// plain queries or observations that re-run when the tables change.
public final class InboxStore: Sendable {
    let writer: any DatabaseWriter

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Schema.migrator().migrate(writer)
    }

    /// On-disk database in WAL mode, as the app uses it.
    public static func open(at url: URL) throws -> InboxStore {
        var config = Configuration()
        config.prepareDatabase { db in try db.execute(sql: "PRAGMA synchronous = NORMAL") }
        return try InboxStore(writer: DatabasePool(path: url.path, configuration: config))
    }

    /// In memory, for tests and previews.
    public static func inMemory() throws -> InboxStore { try InboxStore(writer: DatabaseQueue()) }

    public static func now() -> Int { Int(Date().timeIntervalSince1970) }

    // MARK: servers and channels

    static func serverId(_ db: Database, origin: String, now: Int) throws -> Int64 {
        if let id = try Int64.fetchOne(db, sql: "SELECT id FROM server WHERE origin = ?", arguments: [origin]) { return id }
        try db.execute(sql: "INSERT INTO server (origin, createdAt) VALUES (?, ?)", arguments: [origin, now])
        return db.lastInsertedRowID
    }

    static func channelId(_ db: Database, serverId: Int64, topic: String, now: Int, subscribed: Bool = false, tags: [String] = []) throws -> Int64 {
        if let id = try Int64.fetchOne(
            db, sql: "SELECT id FROM channel WHERE serverId = ? AND topic = ?", arguments: [serverId, topic])
        {
            if subscribed { try db.execute(sql: "UPDATE channel SET subscribed = 1 WHERE id = ?", arguments: [id]) }
            return id
        }
        let look = ChannelDefaults.look(topic: topic, tags: tags)
        try db.execute(
            sql: "INSERT INTO channel (serverId, topic, icon, hue, subscribed, addedAt) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [serverId, topic, "symbol:" + look.symbol, look.hue, subscribed, now])
        return db.lastInsertedRowID
    }

    /// Makes `topics` the followed set for `origin`: new ones are created, the rest are unfollowed (their messages stay).
    public func setSubscribed(origin: String, topics: [String], now: Int = InboxStore.now()) throws {
        try writer.write { db in
            let server = try Self.serverId(db, origin: origin, now: now)
            try db.execute(sql: "UPDATE channel SET subscribed = 0 WHERE serverId = ?", arguments: [server])
            for topic in topics { _ = try Self.channelId(db, serverId: server, topic: topic, now: now, subscribed: true) }
        }
    }

    // MARK: apply

    /// Applies a batch of events in one transaction: revisions per `RevisionPolicy`, the sequence ledger, channel cursors.
    /// `origin` is the ntfy server the topics belong to.
    ///
    /// `historyIsRead`: a message older than its channel's first appearance (less `historyGrace`) is stored as read, so history
    /// imported at setup or when a channel is added does not show up as unread; only messages arriving afterwards do.
    public func apply(_ events: [InboxEvent], origin: String, now: Int = InboxStore.now(), historyIsRead: Bool = false) throws -> ApplyResult {
        try writer.write { db in
            var result = ApplyResult()
            guard !events.isEmpty else { result.unread = try Self.unreadCount(db); return result }
            let server = try Self.serverId(db, origin: origin, now: now)
            var channels: [String: Int64] = [:]
            var ledger = try Self.ledger(db)
            var ledgerChanged = false
            var cursors: [String: Int] = [:]
            var firstSeen: [Int64: Int] = [:]
            for e in events {
                let channel: Int64
                if let c = channels[e.topic] { channel = c } else {
                    channel = try Self.channelId(db, serverId: server, topic: e.topic, now: now, tags: e.tags)
                    channels[e.topic] = channel
                }
                var readBefore: Int?
                if historyIsRead {
                    if firstSeen[channel] == nil {
                        firstSeen[channel] = try Int.fetchOne(db, sql: "SELECT addedAt FROM channel WHERE id = ?", arguments: [channel]) ?? now
                    }
                    readBefore = firstSeen[channel].map { $0 - Self.historyGrace }
                }
                let outcome = try Self.applyOne(db, e, channel: channel, result: &result, now: now, readBefore: readBefore)
                result.outcomes.append(outcome)
                if let s = e.seq, s > ledger.contiguous, !ledger.pending.contains(s) { ledger.record(s); ledgerChanged = true }
                if e.via == .stream || e.via == .poll { cursors[e.topic] = max(cursors[e.topic] ?? 0, e.time) }
            }
            for (topic, time) in cursors {
                try db.execute(
                    sql: """
                        UPDATE channel SET cursorTime = MAX(COALESCE(cursorTime, 0), ?) WHERE serverId = ? AND topic = ?
                        """, arguments: [time, server, topic])
            }
            if ledgerChanged { try Self.saveLedger(db, ledger) }
            result.unread = try Self.unreadCount(db)
            return result
        }
    }

    /// Seconds before a channel's first appearance that still count as "just now" (a live message is a moment old when it lands).
    static let historyGrace = 120

    private static func applyOne(_ db: Database, _ e: InboxEvent, channel: Int64, result: inout ApplyResult, now: Int, readBefore: Int?) throws
        -> EventOutcome
    {
        let current = try Row.fetchOne(
            db, sql: "SELECT id, eventId, time, seq, deleted, readAt, attUrl, attPath FROM message WHERE channelId = ? AND logicalId = ?",
            arguments: [channel, e.logicalId])
        let stored = current.map { r -> StoredRevision in
            let readAt: Int? = r["readAt"]
            return StoredRevision(eventId: r["eventId"], time: r["time"], seq: r["seq"], deleted: r["deleted"], read: readAt != nil)
        }
        let action = RevisionPolicy.decide(current: stored, incoming: e)
        var messageId: Int64? = current?["id"]
        let oldPath: String? = current?["attPath"]
        let oldUrl: String? = current?["attUrl"]
        switch action {
        case .insert:
            try insertMessage(db, e, channel: channel, deleted: false, now: now, read: readBefore.map { e.time < $0 } ?? false)
            messageId = db.lastInsertedRowID
        case .replace, .revive:
            let keepFile = e.attachment?.url != nil && e.attachment?.url == oldUrl
            try updateMessage(db, e, id: messageId!, keepAttachment: keepFile, now: now)
            if !keepFile, let oldPath { result.removedPaths.append(oldPath) }
        case .tombstone:
            if let id = messageId {
                try tombstone(db, e, id: id, now: now)
                if let oldPath { result.removedPaths.append(oldPath) }
            } else {
                try insertMessage(db, e, channel: channel, deleted: true, now: now)
                messageId = db.lastInsertedRowID
            }
        case .markRead:
            try db.execute(sql: "UPDATE message SET readAt = ? WHERE id = ?", arguments: [now, messageId!])
        case .ignore: break
        }
        return EventOutcome(
            eventId: e.eventId, topic: e.topic, seq: e.seq, via: e.via, action: action, messageId: messageId, time: e.time)
    }

    private static func encode<T: Encodable>(_ v: T) -> String? {
        (try? JSONEncoder().encode(v)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func contentArguments(_ e: InboxEvent, now: Int) -> [DatabaseValueConvertible?] {
        let att = e.attachment
        return [
            e.eventId, e.notificationId, e.time, e.expires, e.title, e.message, e.priority,
            e.tags.isEmpty ? nil : e.tags.joined(separator: ","), e.level?.rawValue, e.click, e.icon, e.contentType,
            e.actions.isEmpty ? nil : encode(e.actions), e.truncated, e.late, e.via.rawValue, e.seq, e.receivedAt,
            att?.name, att?.type, att?.size, att?.expires, att?.url,
            att.map { AttachmentRules.initialState($0, now: now).rawValue },
        ]
    }

    private static func insertMessage(_ db: Database, _ e: InboxEvent, channel: Int64, deleted: Bool, now: Int, read: Bool = false) throws {
        var args: [DatabaseValueConvertible?]
        if deleted {
            args = [e.eventId, e.notificationId, e.time, nil, nil, nil, 3, nil, nil, nil, nil, nil, nil, false, false, e.via.rawValue,
                    e.seq, e.receivedAt, nil, nil, nil, nil, nil, nil]
        } else {
            args = contentArguments(e, now: now)
        }
        let head: [DatabaseValueConvertible?] = [channel, e.logicalId, deleted, deleted || read ? now : nil]
        try db.execute(
            sql: """
                INSERT INTO message (channelId, logicalId, deleted, readAt, eventId, notificationId, time, expires, title, body,
                    priority, tags, level, click, icon, contentType, actions, truncated, late, via, seq, receivedAt,
                    attName, attType, attSize, attExpires, attUrl, attState)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: StatementArguments(head + args))
    }

    private static func updateMessage(_ db: Database, _ e: InboxEvent, id: Int64, keepAttachment: Bool, now: Int) throws {
        var args = contentArguments(e, now: now)
        var sql = """
            UPDATE message SET deleted = 0, readAt = NULL, eventId = ?, notificationId = ?, time = ?, expires = ?, title = ?,
                body = ?, priority = ?, tags = ?, level = ?, click = ?, icon = ?, contentType = ?, actions = ?, truncated = ?,
                late = ?, via = ?, seq = ?, receivedAt = ?
            """
        if keepAttachment {
            args.removeLast(6)
        } else {
            sql += ", attName = ?, attType = ?, attSize = ?, attExpires = ?, attUrl = ?, attState = ?, attPath = NULL, attBytes = NULL, attError = NULL"
        }
        sql += " WHERE id = ?"
        try db.execute(sql: sql, arguments: StatementArguments(args + [id as DatabaseValueConvertible?]))
    }

    private static func tombstone(_ db: Database, _ e: InboxEvent, id: Int64, now: Int) throws {
        try db.execute(
            sql: """
                UPDATE message SET deleted = 1, readAt = ?, eventId = ?, notificationId = ?, time = ?, seq = ?, via = ?,
                    receivedAt = ?, expires = NULL, title = NULL, body = NULL, tags = NULL, level = NULL, click = NULL,
                    icon = NULL, contentType = NULL, actions = NULL, attName = NULL, attType = NULL, attSize = NULL,
                    attExpires = NULL, attUrl = NULL, attState = NULL, attPath = NULL, attBytes = NULL, attError = NULL
                WHERE id = ?
                """,
            arguments: [now, e.eventId, e.notificationId, e.time, e.seq, e.via.rawValue, e.receivedAt, id])
    }

    // MARK: sequence ledger

    static let ledgerKey = "seq.ledger"

    static func ledger(_ db: Database) throws -> SeqLedger {
        guard let text = try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = ?", arguments: [ledgerKey]),
              let ledger = try? JSONDecoder().decode(SeqLedger.self, from: Data(text.utf8))
        else { return SeqLedger() }
        return ledger
    }

    static func saveLedger(_ db: Database, _ ledger: SeqLedger) throws {
        try db.execute(
            sql: "INSERT INTO kv (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            arguments: [ledgerKey, encode(ledger)])
    }

    /// Sequence numbers that arrived but could not be opened (wrong key): counted as received so they are not asked for again.
    public func recordSeqs(_ seqs: [Int]) throws {
        guard !seqs.isEmpty else { return }
        try writer.write { db in
            var l = try Self.ledger(db)
            seqs.forEach { l.record($0) }
            try Self.saveLedger(db, l)
        }
    }

    /// The relay started a fresh record (sequence numbers from 1 again): what the phone counted above that is meaningless.
    public func resetSeq(to seq: Int) throws {
        try writer.write { db in
            try Self.saveLedger(db, SeqLedger(contiguous: seq))
            try db.execute(sql: "DELETE FROM kv WHERE key = 'receipt.sent'")
        }
    }

    public func ledger() throws -> SeqLedger { try writer.read { try Self.ledger($0) } }

    /// The relay no longer holds numbers up to `seq`; stop waiting for them. Every followed channel is marked incomplete
    /// before `before` (the time of the oldest thing we can still know).
    public func skipSeq(to seq: Int, incompleteBefore before: Int) throws {
        try writer.write { db in
            var l = try Self.ledger(db)
            l.skip(to: seq)
            try Self.saveLedger(db, l)
            try db.execute(
                sql: """
                    UPDATE channel SET historyIncompleteBefore = MAX(COALESCE(historyIncompleteBefore, 0), ?) WHERE subscribed = 1
                    """, arguments: [before])
        }
    }

    // MARK: key-value

    public func kv(_ key: String) throws -> String? {
        try writer.read { try String.fetchOne($0, sql: "SELECT value FROM kv WHERE key = ?", arguments: [key]) }
    }

    public func setKV(_ key: String, _ value: String?) throws {
        try writer.write { db in
            if let value {
                try db.execute(
                    sql: "INSERT INTO kv (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    arguments: [key, value])
            } else {
                try db.execute(sql: "DELETE FROM kv WHERE key = ?", arguments: [key])
            }
        }
    }

    public func kvValue<T: Decodable>(_ key: String, as type: T.Type = T.self) throws -> T? {
        try kv(key).flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    public func setKVValue<T: Encodable>(_ key: String, _ value: T?) throws {
        try setKV(key, value.flatMap { Self.encode($0) })
    }

    // MARK: outbox

    @discardableResult
    public func enqueue(kind: String, payload: String, now: Int = InboxStore.now()) throws -> Int64 {
        try writer.write { db in
            try db.execute(sql: "INSERT INTO outbox (kind, payload, createdAt) VALUES (?, ?, ?)", arguments: [kind, payload, now])
            return db.lastInsertedRowID
        }
    }

    public func outbox(kind: String, limit: Int = 200) throws -> [OutboxItem] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT id, kind, payload, attempts FROM outbox WHERE kind = ? ORDER BY id LIMIT ?", arguments: [kind, limit])
                .map { OutboxItem(id: $0["id"], kind: $0["kind"], payload: $0["payload"], attempts: $0["attempts"]) }
        }
    }

    public func removeOutbox(ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try writer.write { db in
            try db.execute(sql: "DELETE FROM outbox WHERE id IN (\(ids.map { _ in "?" }.joined(separator: ",")))", arguments: StatementArguments(ids))
        }
    }

    public func failOutbox(ids: [Int64], error: String) throws {
        guard !ids.isEmpty else { return }
        try writer.write { db in
            try db.execute(
                sql: "UPDATE outbox SET attempts = attempts + 1, lastError = ? WHERE id IN (\(ids.map { _ in "?" }.joined(separator: ",")))",
                arguments: StatementArguments(([error] as [DatabaseValueConvertible?]) + ids.map { $0 as DatabaseValueConvertible? }))
        }
    }

    // MARK: gateway

    public func recordGateway(origin: String, highSeq: Int?, oldestSeq: Int?, now: Int = InboxStore.now()) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO gateway (origin, createdAt, highSeq, oldestSeq, lastContactAt) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(origin) DO UPDATE SET highSeq = COALESCE(excluded.highSeq, highSeq),
                        oldestSeq = COALESCE(excluded.oldestSeq, oldestSeq), lastContactAt = excluded.lastContactAt
                    """, arguments: [origin, now, highSeq, oldestSeq, now])
        }
    }

    public func gateway(origin: String) throws -> GatewayRecord? {
        try writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM gateway WHERE origin = ?", arguments: [origin]).map {
                GatewayRecord(origin: $0["origin"], highSeq: $0["highSeq"], oldestSeq: $0["oldestSeq"], lastContactAt: $0["lastContactAt"])
            }
        }
    }
}
