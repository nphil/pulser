import Foundation
import GRDB
import InboxCore

extension InboxStore {
    // MARK: read state

    public func markRead(id: Int64, now: Int = InboxStore.now()) throws {
        try writer.write { try $0.execute(sql: "UPDATE message SET readAt = ? WHERE id = ? AND readAt IS NULL", arguments: [now, id]) }
    }

    public func markRead(eventId: String, now: Int = InboxStore.now()) throws {
        try writer.write {
            try $0.execute(sql: "UPDATE message SET readAt = ? WHERE eventId = ? AND readAt IS NULL AND deleted = 0", arguments: [now, eventId])
        }
    }

    public func markUnread(id: Int64) throws {
        try writer.write { try $0.execute(sql: "UPDATE message SET readAt = NULL WHERE id = ? AND deleted = 0", arguments: [id]) }
    }

    /// Everything in the channel, or in the whole inbox when `channel` is nil.
    public func markAllRead(channel: Int64? = nil, now: Int = InboxStore.now()) throws {
        try writer.write { db in
            if let channel {
                try db.execute(sql: "UPDATE message SET readAt = ? WHERE channelId = ? AND readAt IS NULL AND deleted = 0", arguments: [now, channel])
            } else {
                try db.execute(sql: "UPDATE message SET readAt = ? WHERE readAt IS NULL AND deleted = 0", arguments: [now])
            }
        }
    }

    // MARK: delete

    /// Removes a message on this phone only. It leaves a marker at the message's own time, so a replay of it (or of an
    /// older revision) does not bring it back; a newer revision does. Returns the attachment file to delete.
    @discardableResult
    public func deleteMessage(id: Int64, now: Int = InboxStore.now()) throws -> String? {
        try writer.write { db in
            let path = try String.fetchOne(db, sql: "SELECT attPath FROM message WHERE id = ? AND deleted = 0", arguments: [id])
            try db.execute(
                sql: """
                    UPDATE message SET deleted = 1, readAt = ?, title = NULL, body = NULL, tags = NULL, level = NULL, click = NULL,
                        icon = NULL, contentType = NULL, actions = NULL, expires = NULL, attName = NULL, attType = NULL,
                        attSize = NULL, attExpires = NULL, attUrl = NULL, attState = NULL, attPath = NULL, attBytes = NULL,
                        attError = NULL
                    WHERE id = ? AND deleted = 0
                    """, arguments: [now, id])
            return path
        }
    }

    // MARK: channels

    public func updateChannel(id: Int64, _ edit: ChannelEdit) throws {
        try writer.write { db in
            var sets: [String] = []
            var args: [DatabaseValueConvertible?] = []
            func set(_ column: String, _ value: DatabaseValueConvertible?) { sets.append("\(column) = ?"); args.append(value) }
            if let v = edit.name { set("name", v) }
            if let v = edit.icon { set("icon", v) }
            if let v = edit.hue { set("hue", v) }
            if let v = edit.pinned { set("pinned", v) }
            if let v = edit.sortOrder { set("sortOrder", v) }
            if let v = edit.muteUntil { set("muteUntil", v) }
            if let v = edit.sound { set("sound", v) }
            if let v = edit.showIconOnAlerts { set("showIconOnAlerts", v) }
            if let v = edit.actionPolicy { set("actionPolicy", v) }
            if let v = edit.priorityRules {
                let keyed = Dictionary(uniqueKeysWithValues: v.map { (String($0.key), $0.value) })
                set("priorityRules", v.isEmpty ? nil : (try? JSONEncoder().encode(keyed)).map { String(decoding: $0, as: UTF8.self) })
            }
            guard !sets.isEmpty else { return }
            args.append(id)
            try db.execute(sql: "UPDATE channel SET \(sets.joined(separator: ", ")) WHERE id = ?", arguments: StatementArguments(args))
        }
    }

    /// A topic sees history before this time as possibly incomplete.
    public func markIncomplete(topics: [String], before: Int) throws {
        try writer.write { db in
            for t in topics {
                try db.execute(
                    sql: "UPDATE channel SET historyIncompleteBefore = MAX(COALESCE(historyIncompleteBefore, 0), ?) WHERE topic = ?",
                    arguments: [before, t])
            }
        }
    }

    // MARK: action state

    public func setActionState(messageId: Int64, index: Int, state: String, note: String?, now: Int = InboxStore.now()) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO action_state (messageId, actionIndex, state, note, updatedAt) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(messageId, actionIndex) DO UPDATE SET state = excluded.state, note = excluded.note,
                        updatedAt = excluded.updatedAt
                    """, arguments: [messageId, index, state, note, now])
        }
    }

    // MARK: retention

    /// Deletes messages older than `days` (nil keeps everything) and delete markers older than the recovery window, which
    /// no replay can contradict any more. Returns the attachment files to delete.
    @discardableResult
    public func purge(olderThanDays days: Int?, now: Int = InboxStore.now()) throws -> [String] {
        try writer.write { db in
            var paths: [String] = []
            if let days {
                let cutoff = now - days * 86400
                paths = try String.fetchAll(db, sql: "SELECT attPath FROM message WHERE attPath IS NOT NULL AND time < ?", arguments: [cutoff])
                try db.execute(sql: "DELETE FROM message WHERE deleted = 0 AND time < ?", arguments: [cutoff])
            }
            try db.execute(sql: "DELETE FROM message WHERE deleted = 1 AND time < ?", arguments: [now - StreamPlan.recoveryWindow - 86400])
            return paths
        }
    }

    // MARK: attachments

    public func attachment(messageId: Int64) throws -> AttachmentInfo? {
        try writer.read { db in try Row.fetchOne(db, sql: "SELECT * FROM message WHERE id = ?", arguments: [messageId]).flatMap { AttachmentInfo(row: $0) } }
    }

    public func setAttachment(messageId: Int64, state: AttachmentState, path: String? = nil, bytes: Int? = nil, error: String? = nil) throws {
        try writer.write { db in
            try db.execute(
                sql: "UPDATE message SET attState = ?, attPath = ?, attBytes = ?, attError = ? WHERE id = ? AND attState IS NOT NULL",
                arguments: [state.rawValue, path, bytes, error, messageId])
        }
    }

    /// Files whose state says they should be fetched when conditions allow.
    public func attachmentJobs(states: [AttachmentState] = [.notDownloaded, .waitingForHome], limit: Int = 100) throws -> [AttachmentJob] {
        try writer.read { db in
            let marks = states.map { _ in "?" }.joined(separator: ",")
            return try Row.fetchAll(
                db,
                sql: """
                    SELECT m.id, m.eventId, c.topic, m.attName, m.attType, m.attSize, m.attExpires, m.attUrl, m.attState
                    FROM message m JOIN channel c ON c.id = m.channelId
                    WHERE m.deleted = 0 AND m.attUrl IS NOT NULL AND m.attState IN (\(marks)) ORDER BY m.time DESC LIMIT ?
                    """, arguments: StatementArguments(states.map { $0.rawValue as DatabaseValueConvertible? } + [limit])
            ).map { r in
                AttachmentJob(
                    messageId: r["id"], eventId: r["eventId"], topic: r["topic"],
                    attachment: NtfyAttachment(name: r["attName"], type: r["attType"], size: r["attSize"], expires: r["attExpires"], url: r["attUrl"]),
                    state: AttachmentState(rawValue: r["attState"]) ?? .notDownloaded)
            }
        }
    }

    /// Marks files whose expiry has passed. Returns paths of downloaded ones that are now stale (kept: they are on the phone).
    public func expireAttachments(now: Int = InboxStore.now()) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    UPDATE message SET attState = 'expired' WHERE attState IN ('notDownloaded', 'waitingForHome', 'failed')
                        AND attExpires IS NOT NULL AND attExpires > 0 AND attExpires <= ?
                    """, arguments: [now])
        }
    }

    public func downloadsUsage() throws -> (count: Int, bytes: Int) {
        try writer.read { db in
            let r = try Row.fetchOne(db, sql: "SELECT COUNT(*) AS n, COALESCE(SUM(attBytes), 0) AS b FROM message WHERE attState = 'ready'")
            return (r?["n"] ?? 0, r?["b"] ?? 0)
        }
    }

    /// Forgets every downloaded file; they can be fetched again. Returns the paths to delete.
    public func clearDownloads() throws -> [String] {
        try writer.write { db in
            let paths = try String.fetchAll(db, sql: "SELECT attPath FROM message WHERE attPath IS NOT NULL")
            try db.execute(sql: "UPDATE message SET attState = 'notDownloaded', attPath = NULL, attBytes = NULL, attError = NULL WHERE attState IN ('ready', 'downloading', 'failed')")
            return paths
        }
    }
}

extension InboxStore {
    /// Deletes every message of a channel on this phone only (same markers as `deleteMessage`). Returns the attachment files to delete.
    public func clearChannelHistory(channel: Int64, now: Int = InboxStore.now()) throws -> [String] {
        try writer.write { db in
            let paths = try String.fetchAll(db, sql: "SELECT attPath FROM message WHERE channelId = ? AND deleted = 0 AND attPath IS NOT NULL", arguments: [channel])
            try db.execute(
                sql: """
                    UPDATE message SET deleted = 1, readAt = ?, title = NULL, body = NULL, tags = NULL, level = NULL, click = NULL,
                        icon = NULL, contentType = NULL, actions = NULL, expires = NULL, attName = NULL, attType = NULL,
                        attSize = NULL, attExpires = NULL, attUrl = NULL, attState = NULL, attPath = NULL, attBytes = NULL,
                        attError = NULL
                    WHERE channelId = ? AND deleted = 0
                    """, arguments: [now, channel])
            return paths
        }
    }
}
