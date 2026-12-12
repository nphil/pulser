import Foundation
import Testing
import InboxCore
@testable import InboxStore

let origin = "https://ntfy.example.net"

func ev(
    _ id: String, topic: String = "t", logical: String? = nil, time: Int, kind: EventKind = .message, title: String? = nil,
    body: String? = nil, priority: Int = 3, seq: Int? = nil, via: EventVia = .stream, attachment: NtfyAttachment? = nil
) -> InboxEvent {
    InboxEvent(
        eventId: id, topic: topic, logicalId: logical ?? id, kind: kind, time: time, title: title, message: body, priority: priority,
        attachment: attachment, seq: seq, via: via, notificationId: "n-" + id, receivedAt: time)
}

@Suite struct StoreRevisionTests {
    @Test func insertUpdateDeleteClearThroughTheDatabase() throws {
        let s = try InboxStore.inMemory()
        var r = try s.apply([ev("e1", logical: "job", time: 10, title: "one"), ev("x", time: 11)], origin: origin)
        #expect(r.inserted == 2 && r.unread == 2)
        r = try s.apply([ev("e2", logical: "job", time: 20, title: "two")], origin: origin)
        #expect(r.replaced == 1)
        #expect(try s.inboxPage().rows.map(\.title) == ["two", nil])
        // Duplicate and older revision change nothing.
        r = try s.apply([ev("e2", logical: "job", time: 20), ev("e0", logical: "job", time: 5)], origin: origin)
        #expect(!r.changed && r.ignored == 2)
        // A clear marks read; an update unreads it again.
        r = try s.apply([ev("c", logical: "job", time: 21, kind: .clear)], origin: origin)
        #expect(r.cleared == 1 && r.unread == 1)
        r = try s.apply([ev("e3", logical: "job", time: 30, title: "three")], origin: origin)
        #expect(r.unread == 2)
        // Delete hides it and an older revision cannot bring it back.
        r = try s.apply([ev("d", logical: "job", time: 40, kind: .delete)], origin: origin)
        #expect(r.tombstoned == 1 && r.unread == 1)
        r = try s.apply([ev("e3", logical: "job", time: 30), ev("e2", logical: "job", time: 20)], origin: origin)
        #expect(!r.changed)
        #expect(try s.inboxPage().rows.count == 1)
        // Delete arriving before the message it targets.
        r = try s.apply([ev("d2", logical: "later", time: 60, kind: .delete), ev("l1", logical: "later", time: 50)], origin: origin)
        #expect(r.tombstoned == 1 && r.ignored == 1)
        #expect(try s.inboxPage().rows.count == 1)
    }

    @Test func attentionCountsUnreadHighAndUrgentOnly() throws {
        let s = try InboxStore.inMemory()
        _ = try s.apply([ev("a", time: 1, priority: 5), ev("b", time: 2, priority: 4), ev("c", time: 3, priority: 3), ev("d", time: 4, priority: 1)], origin: origin)
        #expect(try s.attentionCount() == 2 && s.unreadCount() == 4)
        let id = try #require(try s.inboxPage().rows.first { $0.priority == 5 }?.id)
        try s.markRead(id: id)
        #expect(try s.attentionCount() == 1)
    }

    @Test func topicsKeepTheirOwnLogicalIds() throws {
        let s = try InboxStore.inMemory()
        _ = try s.apply([ev("a", topic: "backup", logical: "j", time: 1), ev("b", topic: "media", logical: "j", time: 2)], origin: origin)
        _ = try s.apply([ev("c", topic: "media", logical: "j", time: 3, kind: .delete)], origin: origin)
        #expect(try s.inboxPage().rows.map(\.topic) == ["backup"])
    }

    @Test func localDeleteBlocksAReplayButNotANewerRevision() throws {
        let s = try InboxStore.inMemory()
        _ = try s.apply([ev("a", logical: "j", time: 10, title: "x")], origin: origin)
        let id = try #require(try s.inboxPage().rows.first?.id)
        try s.deleteMessage(id: id)
        #expect(try s.inboxPage().rows.isEmpty && s.unreadCount() == 0)
        #expect(try s.apply([ev("a", logical: "j", time: 10, title: "x")], origin: origin).changed == false)
        #expect(try s.apply([ev("b", logical: "j", time: 20, title: "y")], origin: origin).revived == 1)
        #expect(try s.inboxPage().rows.count == 1)
    }

    @Test func sequenceLedgerIsPartOfTheSameTransaction() throws {
        let s = try InboxStore.inMemory()
        _ = try s.apply([ev("a", time: 1, seq: 1, via: .push), ev("c", time: 3, seq: 3, via: .push)], origin: origin)
        #expect(try s.ledger().contiguous == 1)
        _ = try s.apply([ev("b", time: 2, seq: 2, via: .journal)], origin: origin)
        #expect(try s.ledger().contiguous == 3)
        try s.skipSeq(to: 10, incompleteBefore: 500)
        #expect(try s.ledger().contiguous == 10)
    }

    @Test func cursorsComeOnlyFromNtfyItself() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["t", "u"])
        _ = try s.apply([ev("a", time: 100, via: .push), ev("b", topic: "u", time: 50, via: .stream)], origin: origin)
        #expect(try s.cursors() == ["u": 50])
        _ = try s.apply([ev("c", time: 70, via: .poll)], origin: origin)
        #expect(try s.cursors() == ["t": 70, "u": 50])
    }
}

@Suite struct StoreQueryTests {
    @Test func filtersPagingSearchAndSummaries() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["backup", "media", "quiet"])
        var events: [InboxEvent] = []
        for i in 1...120 {
            events.append(ev("b\(i)", topic: i % 2 == 0 ? "backup" : "media", time: 1000 + i, title: "Report \(i)", body: i == 7 ? "disk almost full" : "ok", priority: i % 10 == 0 ? 5 : 3))
        }
        _ = try s.apply(events, origin: origin)
        let first = try s.inboxPage(limit: 50)
        #expect(first.rows.count == 50 && first.rows[0].title == "Report 120" && first.next != nil)
        let second = try s.inboxPage(after: first.next, limit: 50)
        #expect(second.rows[0].title == "Report 70")
        let third = try s.inboxPage(after: second.next, limit: 50)
        #expect(third.rows.count == 20 && third.next == nil)
        #expect(try s.inboxPage(filter: .important, limit: 100).rows.count == 12)
        try s.markAllRead()
        #expect(try s.inboxPage(filter: .unread).rows.isEmpty)
        // Paging stays put when something new arrives.
        _ = try s.apply([ev("new", time: 5000)], origin: origin)
        #expect(try s.inboxPage(after: first.next, limit: 50).rows[0].title == "Report 70")

        #expect(try s.search("disk").map(\.title) == ["Report 7"])
        #expect(try s.search("alm ful").count == 1)
        #expect(try s.search("   ").isEmpty && s.search("zzzz").isEmpty)

        let summaries = try s.channelSummaries()
        #expect(summaries.map(\.channel.topic) == ["t", "backup", "media", "quiet"])
        let backup = try #require(summaries.first { $0.channel.topic == "backup" })
        #expect(backup.total == 60 && backup.unread == 0 && backup.lastTitle == "Report 120")
        #expect(summaries.last?.channel.topic == "quiet" && summaries.last?.total == 0)
        #expect(try s.channelPage(channel: backup.channel.id, limit: 100).rows.count == 60)
    }

    @Test func searchFollowsEditsAndDeletes() throws {
        let s = try InboxStore.inMemory()
        _ = try s.apply([ev("a", logical: "j", time: 1, title: "alpha")], origin: origin)
        #expect(try s.search("alpha").count == 1)
        _ = try s.apply([ev("b", logical: "j", time: 2, title: "beta")], origin: origin)
        #expect(try s.search("alpha").isEmpty && s.search("beta").count == 1)
        _ = try s.apply([ev("c", logical: "j", time: 3, kind: .delete)], origin: origin)
        #expect(try s.search("beta").isEmpty)
    }

    @Test func detailCarriesActionsAndStates() throws {
        let s = try InboxStore.inMemory()
        var e = ev("a", time: 10, title: "Hi")
        e.actions = [NtfyAction(action: "view", label: "Open", url: "https://x.example")]
        e.click = "https://click.example"
        _ = try s.apply([e], origin: origin)
        let id = try #require(try s.inboxPage().rows.first?.id)
        try s.setActionState(messageId: id, index: 0, state: "done", note: "ok")
        let d = try #require(try s.message(eventId: "a"))
        #expect(d.actions.count == 1 && d.click == "https://click.example" && d.actionStates[0]?.state == "done" && d.row.hasActions)
        #expect(try s.message(eventId: "nope") == nil)
        try s.markRead(eventId: "a")
        #expect(try s.message(id: id)?.row.read == true)
        #expect(try s.unreadNotificationIds().isEmpty)
    }

    @Test func channelEditsAndRules() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["a", "b"])
        let id = try #require(try s.channel(topic: "a")?.id)
        try s.updateChannel(id: id, ChannelEdit(name: .some("Alpha"), pinned: true, muteUntil: .some(900), priorityRules: [4: RuleEntry(level: .active, sound: nil)]))
        let c = try #require(try s.channel(id: id))
        #expect(c.displayName == "Alpha" && c.pinned && c.muteUntil == 900 && c.priorityRules[4]?.level == .active)
        try s.updateChannel(id: id, ChannelEdit(muteUntil: .some(nil)))
        #expect(try s.channel(id: id)?.muteUntil == nil)
        let table = RulesBuilder.table(defaults: RuleTable.builtIn, channels: try s.channels().map(\.ruleInput), now: 100)
        #expect(table.topics.keys.sorted() == ["a"])
        try s.setSubscribed(origin: origin, topics: ["b"])
        #expect(try s.subscribedTopics() == ["b"])
    }

    @Test func observationDeliversChanges() async throws {
        let s = try InboxStore.inMemory()
        var it = s.observeInbox().makeAsyncIterator()
        #expect(try await it.next()?.rows.isEmpty == true)
        _ = try s.apply([ev("a", time: 1, title: "A")], origin: origin)
        #expect(try await it.next()?.rows.map(\.title) == ["A"])
    }
}

@Suite struct StoreRetentionTests {
    @Test func purgeKeepsRecentAndDropsOldWithTheirFiles() throws {
        let s = try InboxStore.inMemory()
        let now = 100 * 86400
        var old = ev("old", time: now - 40 * 86400, attachment: NtfyAttachment(name: "a.png", url: origin + "/file/a"))
        old.attachment = NtfyAttachment(name: "a.png", url: origin + "/file/a")
        _ = try s.apply([old, ev("new", time: now - 5 * 86400), ev("gone", logical: "g", time: now - 20 * 86400, kind: .delete)], origin: origin, now: now)
        let id = try #require(try s.inboxPage(limit: 10).rows.first { $0.eventId == "old" }?.id)
        try s.setAttachment(messageId: id, state: .ready, path: "Attachments/old/a.png", bytes: 5)
        #expect(try s.purge(olderThanDays: 30, now: now) == ["Attachments/old/a.png"])
        #expect(try s.inboxPage().rows.map(\.eventId) == ["new"])
        // The delete marker outlives the retention days until the recovery window has passed (8 days here: 20 > 8, so gone).
        #expect(try s.apply([ev("g1", logical: "g", time: now - 25 * 86400)], origin: origin, now: now).changed)
        #expect(try s.purge(olderThanDays: nil, now: now).isEmpty)
    }

    @Test func attachmentLifecycle() throws {
        let s = try InboxStore.inMemory()
        let a = NtfyAttachment(name: "f.pdf", type: "application/pdf", size: 10, expires: 5000, url: origin + "/file/f")
        let r = try s.apply([ev("a", time: 10, attachment: a), ev("b", time: 11, attachment: NtfyAttachment(name: "z", expires: 5, url: origin + "/file/z"))], origin: origin, now: 100)
        #expect(r.newMessageIds.count == 2)
        let jobs = try s.attachmentJobs()
        #expect(jobs.map(\.eventId) == ["a"])
        let id = try #require(jobs.first { $0.eventId == "a" }?.messageId)
        try s.setAttachment(messageId: id, state: .downloading, bytes: 3)
        #expect(try s.attachment(messageId: id)?.state == .downloading)
        try s.setAttachment(messageId: id, state: .ready, path: "Attachments/a/f.pdf", bytes: 10)
        #expect(try s.downloadsUsage() == (1, 10))
        // An update that keeps the same file keeps the download; a different file drops it and reports the old path.
        let same = try s.apply([ev("a2", logical: "a", time: 20, attachment: a)], origin: origin, now: 100)
        #expect(same.removedPaths.isEmpty)
        #expect(try s.attachment(messageId: id)?.state == .ready)
        let other = try s.apply([ev("a3", logical: "a", time: 30, attachment: NtfyAttachment(name: "g", url: origin + "/file/g"))], origin: origin, now: 100)
        #expect(other.removedPaths == ["Attachments/a/f.pdf"])
        #expect(try s.attachment(messageId: id)?.state == .notDownloaded)
        try s.setAttachment(messageId: id, state: .ready, path: "Attachments/a/g", bytes: 1)
        #expect(try s.clearDownloads() == ["Attachments/a/g"])
        #expect(try s.attachment(messageId: id)?.state == .notDownloaded)
        try s.expireAttachments(now: 10_000)
        #expect(try s.attachmentJobs().map(\.eventId) == ["a3"])
    }

    @Test func kvAndOutbox() throws {
        let s = try InboxStore.inMemory()
        try s.setKVValue("k", RegistrationState(revision: 4, fingerprint: "f", registeredAt: 9))
        #expect(try s.kvValue("k", as: RegistrationState.self)?.revision == 4)
        try s.setKV("k", nil)
        #expect(try s.kv("k") == nil)
        let a = try s.enqueue(kind: "receipt", payload: "1"), b = try s.enqueue(kind: "receipt", payload: "2")
        try s.failOutbox(ids: [a], error: "x")
        #expect(try s.outbox(kind: "receipt").map(\.attempts) == [1, 0])
        try s.removeOutbox(ids: [a, b])
        #expect(try s.outbox(kind: "receipt").isEmpty)
        try s.recordGateway(origin: "https://r", highSeq: 5, oldestSeq: 1, now: 7)
        try s.recordGateway(origin: "https://r", highSeq: 9, oldestSeq: nil, now: 8)
        #expect(try s.gateway(origin: "https://r") == GatewayRecord(origin: "https://r", highSeq: 9, oldestSeq: 1, lastContactAt: 8))
    }
}

/// Generous ceilings that catch an accidental scan per row, not a stopwatch on a particular machine.
@Suite struct StorePerformanceTests {
    @Test func tenThousandInsertsAndAPage() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-perf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try InboxStore.open(at: dir.appendingPathComponent("db.sqlite"))
        let events = (0..<10_000).map { ev("e\($0)", topic: "t\($0 % 20)", time: 1_000_000 + $0, title: "Title \($0)", body: "Body text number \($0)", seq: $0 + 1, via: .journal) }
        let t0 = Date()
        let r = try s.apply(events, origin: origin)
        let insert = Date().timeIntervalSince(t0)
        #expect(r.inserted == 10_000 && insert < 5, "insert took \(insert)s")
        let t1 = Date()
        let page = try s.inboxPage(limit: 200)
        let pageTime = Date().timeIntervalSince(t1)
        #expect(page.rows.count == 200 && pageTime < 0.25, "page took \(pageTime)s")
        let t2 = Date()
        #expect(try s.search("Title 99").isEmpty == false)
        _ = try s.channelSummaries()
        #expect(Date().timeIntervalSince(t2) < 1)
        #expect(try s.ledger().contiguous == 10_000)
    }
}

@Suite struct HistoryReadTests {
    @Test func historyOlderThanTheChannelIsReadAndNewMessagesAreUnread() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["t"], now: 1000)
        let events = [
            ev("old", time: 100, seq: nil), ev("week", time: 1000 - 7 * 86400),
            ev("justBefore", time: 1000 - 30), ev("live", time: 1005), ev("later", time: 5000),
        ]
        let r = try s.apply(events, origin: origin, now: 6000, historyIsRead: true)
        #expect(r.inserted == 5 && r.unread == 3)
        let unread = try s.inboxPage(filter: .unread).rows.map(\.eventId)
        #expect(Set(unread) == ["justBefore", "live", "later"])
        // Off by default: everything stays unread, as the plain store tests expect.
        let t = try InboxStore.inMemory()
        try t.setSubscribed(origin: origin, topics: ["t"], now: 1000)
        #expect(try t.apply(events, origin: origin, now: 6000).unread == 5)
    }

    @Test func aNewerRevisionOfReadHistoryIsUnreadAgain() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["t"], now: 1000)
        _ = try s.apply([ev("a", logical: "job", time: 10)], origin: origin, now: 2000, historyIsRead: true)
        #expect(try s.unreadCount() == 0)
        _ = try s.apply([ev("b", logical: "job", time: 1500)], origin: origin, now: 2000, historyIsRead: true)
        #expect(try s.unreadCount() == 1)
    }

    @Test func newChannelsGetFriendlyDefaults() throws {
        let s = try InboxStore.inMemory()
        try s.setSubscribed(origin: origin, topics: ["beastnas-media"], now: 10)
        _ = try s.apply([ev("a", topic: "disk-alerts", time: 11)], origin: origin, now: 12)
        let byTopic = Dictionary(uniqueKeysWithValues: try s.channels().map { ($0.topic, $0) })
        #expect(byTopic["beastnas-media"]?.displayName == "Media" && byTopic["beastnas-media"]?.icon == "symbol:play.rectangle")
        #expect(byTopic["disk-alerts"]?.displayName == "Disk Alerts" && byTopic["disk-alerts"]?.icon == "symbol:internaldrive")
        #expect(try s.inboxPage().rows.first?.channelName == "Disk Alerts")
    }
}
