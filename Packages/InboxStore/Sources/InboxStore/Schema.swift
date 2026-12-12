import GRDB
import InboxCore

/// Schema of PLAN 5.3. Migrations only ever add: a released migration is never edited.
enum Schema {
    static func migrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE server (
                    id INTEGER PRIMARY KEY,
                    origin TEXT NOT NULL UNIQUE,
                    name TEXT,
                    createdAt INTEGER NOT NULL
                );

                CREATE TABLE gateway (
                    id INTEGER PRIMARY KEY,
                    origin TEXT NOT NULL UNIQUE,
                    deviceName TEXT,
                    createdAt INTEGER NOT NULL,
                    highSeq INTEGER,
                    oldestSeq INTEGER,
                    lastContactAt INTEGER
                );

                CREATE TABLE channel (
                    id INTEGER PRIMARY KEY,
                    serverId INTEGER NOT NULL REFERENCES server(id) ON DELETE CASCADE,
                    topic TEXT NOT NULL,
                    name TEXT,
                    icon TEXT NOT NULL DEFAULT 'symbol:bell.fill',
                    hue INTEGER NOT NULL,
                    pinned INTEGER NOT NULL DEFAULT 0,
                    sortOrder INTEGER NOT NULL DEFAULT 0,
                    muteUntil INTEGER,
                    sound TEXT,
                    showIconOnAlerts INTEGER NOT NULL DEFAULT 1,
                    actionPolicy TEXT,
                    priorityRules TEXT,
                    subscribed INTEGER NOT NULL DEFAULT 0,
                    cursorTime INTEGER,
                    historyIncompleteBefore INTEGER,
                    addedAt INTEGER NOT NULL,
                    UNIQUE (serverId, topic)
                );

                CREATE TABLE message (
                    id INTEGER PRIMARY KEY,
                    channelId INTEGER NOT NULL REFERENCES channel(id) ON DELETE CASCADE,
                    logicalId TEXT NOT NULL,
                    eventId TEXT NOT NULL,
                    notificationId TEXT NOT NULL DEFAULT '',
                    time INTEGER NOT NULL,
                    expires INTEGER,
                    title TEXT,
                    body TEXT,
                    priority INTEGER NOT NULL DEFAULT 3,
                    tags TEXT,
                    level TEXT,
                    click TEXT,
                    icon TEXT,
                    contentType TEXT,
                    actions TEXT,
                    truncated INTEGER NOT NULL DEFAULT 0,
                    late INTEGER NOT NULL DEFAULT 0,
                    readAt INTEGER,
                    deleted INTEGER NOT NULL DEFAULT 0,
                    via TEXT NOT NULL,
                    seq INTEGER,
                    receivedAt INTEGER NOT NULL,
                    attName TEXT,
                    attType TEXT,
                    attSize INTEGER,
                    attExpires INTEGER,
                    attUrl TEXT,
                    attState TEXT,
                    attPath TEXT,
                    attBytes INTEGER,
                    attError TEXT,
                    UNIQUE (channelId, logicalId)
                );
                CREATE INDEX message_inbox ON message (deleted, time DESC, id DESC);
                CREATE INDEX message_channel ON message (channelId, deleted, time DESC, id DESC);
                CREATE INDEX message_unread ON message (time DESC, id DESC) WHERE deleted = 0 AND readAt IS NULL;
                CREATE INDEX message_event ON message (eventId);
                CREATE INDEX message_attachment ON message (attState) WHERE attState IS NOT NULL;

                CREATE TABLE action_state (
                    messageId INTEGER NOT NULL REFERENCES message(id) ON DELETE CASCADE,
                    actionIndex INTEGER NOT NULL,
                    state TEXT NOT NULL,
                    note TEXT,
                    updatedAt INTEGER NOT NULL,
                    PRIMARY KEY (messageId, actionIndex)
                );

                CREATE TABLE outbox (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    kind TEXT NOT NULL,
                    payload TEXT NOT NULL,
                    createdAt INTEGER NOT NULL,
                    attempts INTEGER NOT NULL DEFAULT 0,
                    lastError TEXT
                );
                CREATE INDEX outbox_kind ON outbox (kind, id);

                CREATE TABLE kv (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                """)
            // Full-text search over title and body, kept in step with `message` by triggers GRDB writes.
            try db.create(virtualTable: "message_fts", using: FTS5()) { t in
                t.synchronize(withTable: "message")
                t.tokenizer = .unicode61()
                t.column("title")
                t.column("body")
            }
        }

        // Channels nobody customised (no name, the bell, the hash hue) take the friendly default for their topic.
        migrator.registerMigration("v2-channel-defaults") { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, topic, hue FROM channel WHERE name IS NULL AND icon = 'symbol:bell.fill'")
            for row in rows {
                let topic: String = row["topic"], hue: Int = row["hue"], id: Int64 = row["id"]
                guard hue == Hue.index(forTopic: topic) else { continue }
                let tagText = try String.fetchOne(
                    db, sql: "SELECT tags FROM message WHERE channelId = ? AND tags IS NOT NULL ORDER BY time DESC LIMIT 1", arguments: [id])
                let look = ChannelDefaults.look(topic: topic, tags: tagText.map { $0.split(separator: ",").map(String.init) } ?? [])
                try db.execute(sql: "UPDATE channel SET icon = ?, hue = ? WHERE id = ?", arguments: ["symbol:" + look.symbol, look.hue, id])
            }
        }

        return migrator
    }
}
