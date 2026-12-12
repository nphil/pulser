import Foundation
import Testing
import InboxCore
import InboxStore
@testable import InboxSync

@Suite struct SyncEngineTests {
    @Test func coldSyncJournalThenReplayThenLive() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a", "b"])
        rig.relay.s.with { $0.entries = [
            sealedEntry(seq: 1, id: "j1", topic: "a", time: now - 300), sealedEntry(seq: 2, id: "j2", topic: "a", time: now - 200),
            sealedEntry(seq: 3, id: "j3", topic: "b", time: now - 100),
        ] }
        // ntfy replays one of the journal's events again plus older ones the journal never had.
        rig.ntfy.s.with { $0.history = [nev("j2", "a", now - 200), nev("old-a", "a", now - 5000), nev("old-b", "b", now - 4000)] }
        await rig.engine.start()
        try await waitUntil("live") { await rig.engine.state == .live }
        #expect(try rig.ids() == ["j1", "j2", "j3", "old-a", "old-b"])
        #expect(try rig.store.ledger().contiguous == 3)
        #expect(rig.ntfy.s.get.polls.map(\.since) == ["all"] && Set(rig.ntfy.s.get.polls[0].topics) == ["a", "b"])
        #expect(try rig.store.cursors() == ["a": now - 200, "b": now - 4000])
        try await waitUntil("receipts") { rig.relay.s.get.receiptCalls.last?.contiguous == 3 }
        #expect(rig.relay.s.get.receiptCalls.last?.items.map(\.s).sorted() == [1, 2, 3])
        // The new live event arrives in the one open stream.
        rig.ntfy.publish(nev("live1", "a", now + 1))
        try await waitUntil("live event") { try rig.ids().contains("live1") }
        #expect(rig.ntfy.s.get.streams.count == 1)
        await rig.engine.stop()
        #expect(await rig.engine.state == .stopped)
    }

    @Test func incrementalSyncStartsAtTheCursorAndAsksOnlyForWhatIsMissing() async throws {
        let store = try InboxStore.inMemory()
        let first = try Rig(store: store)
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        first.relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "j1", topic: "a", time: now - 50)] }
        first.ntfy.s.with { $0.history = [nev("n1", "a", now - 40)] }
        await first.engine.start()
        try await waitUntil { try first.ids() == ["j1", "n1"] }
        await first.engine.stop()

        let second = try Rig(store: store)
        second.relay.s.with { $0.entries = first.relay.s.get.entries + [sealedEntry(seq: 2, id: "j2", topic: "a", time: now - 10)] }
        second.ntfy.s.with { $0.history = [nev("n1", "a", now - 40), nev("n2", "a", now - 20)] }
        await second.engine.start()
        try await waitUntil { try second.ids() == ["j1", "n1", "j2", "n2"] }
        #expect(second.relay.s.get.journalAfters.first == 1)
        #expect(second.ntfy.s.get.polls.isEmpty)
        #expect(second.ntfy.s.get.streams.first?.since == now - 40 - 60)
        await second.engine.stop()
    }

    @Test func duplicatesAcrossRoutesStoreOnce() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "x", topic: "a", time: now - 5)] }
        rig.ntfy.s.with { $0.history = [nev("x", "a", now - 5)] }
        // The same push also sits in the extension's folder.
        rig.folder.events.with { $0 = [("f1", EventFile(s: 1, notificationId: "nid", threadId: "t", at: now, event: SealedEvent(e: "x", t: "a", l: "x", ts: now - 5)))] }
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        #expect(try rig.store.inboxPage().rows.count == 1)
        #expect(rig.folder.discarded.get == ["f1"])
        rig.ntfy.publish(nev("x", "a", now - 5))
        try await Task.sleep(for: .milliseconds(40))
        #expect(try rig.store.inboxPage().rows.count == 1)
        await rig.engine.stop()
    }

    @Test func historyAtFirstSyncIsReadAndOnlyNewMessagesAreUnread() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"], now: now)
        rig.relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "j1", topic: "a", time: now - 300), sealedEntry(seq: 2, id: "j2", topic: "a", time: now - 10)] }
        rig.ntfy.s.with { $0.history = [nev("old-a", "a", now - 5000)] }
        await rig.engine.start()
        try await waitUntil("live") { await rig.engine.state == .live }
        #expect(try rig.ids() == ["j1", "j2", "old-a"])
        #expect(try rig.store.unreadCount() == 1)
        rig.ntfy.publish(nev("live1", "a", now + 1))
        try await waitUntil("live event") { try rig.store.unreadCount() == 2 }
        await rig.engine.stop()
    }

    @Test func updateDeleteAndClearFollowTheStream() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"], now: now - 1000)
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        rig.ntfy.publish(nev("e1", "a", now + 1, seqId: "job", title: "one"))
        rig.ntfy.publish(nev("o1", "a", now + 2, title: "other"))
        try await waitUntil { try rig.titles().count == 2 }
        rig.ntfy.publish(nev("e2", "a", now + 3, seqId: "job", title: "two"))
        try await waitUntil { try rig.titles().contains("two") }
        #expect(try rig.titles().contains("one") == false && rig.store.inboxPage().rows.count == 2)
        rig.ntfy.publish(nev("c1", "a", now + 4, seqId: "job", event: "message_clear"))
        try await waitUntil { try rig.store.unreadCount() == 1 }
        rig.ntfy.publish(nev("d1", "a", now + 5, seqId: "job", event: "message_delete"))
        try await waitUntil { try rig.titles() == ["other"] }
        // An older revision replayed later does not bring it back.
        rig.ntfy.publish(nev("e1", "a", now + 1, seqId: "job", title: "one"))
        try await Task.sleep(for: .milliseconds(40))
        #expect(try rig.titles() == ["other"])
        await rig.engine.stop()
    }

    @Test func awayThenHomeAgain() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.relay.reachable = false
        rig.ntfy.s.with { $0.reachable = false }
        await rig.engine.start()
        try await waitUntil("away") { await rig.engine.state == .away }
        // A push that the extension stored while away still reaches the database.
        rig.folder.events.with { $0 = [("f1", EventFile(s: 1, notificationId: "n", threadId: "t", at: now, event: SealedEvent(e: "p1", t: "a", l: "p1", ts: now - 1, ti: "pushed")))] }
        try await waitUntil("push imported") { try rig.titles() == ["pushed"] }
        #expect(await rig.engine.state == .away)
        // Home again: the journal fills what push missed, and the registration hook runs.
        rig.relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "p1", topic: "a", time: now - 1), sealedEntry(seq: 2, id: "missed", topic: "a", time: now - 2)] }
        rig.relay.reachable = true
        rig.ntfy.s.with { $0.reachable = true }
        await rig.engine.nudge()
        try await waitUntil("live") { await rig.engine.state == .live }
        #expect(try rig.ids() == ["p1", "missed"])
        #expect(rig.homes.get >= 1)
        #expect(rig.states.get.contains(.away))
        await rig.engine.stop()
    }

    @Test func publishedWhileReconnectingIsReplayed() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.ntfy.s.with { $0.history = [nev("n1", "a", now - 30)] }
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        try await waitUntil { try rig.ids() == ["n1"] }
        // The connection drops and ntfy is down; something is published meanwhile (same second as the cursor, then later).
        rig.ntfy.s.with { $0.reachable = false }
        rig.ntfy.dropConnection()
        rig.ntfy.s.with { $0.history += [nev("gap1", "a", now - 30), nev("gap2", "a", now - 10)] }
        try await Task.sleep(for: .milliseconds(30))
        rig.ntfy.s.with { $0.reachable = true }
        await rig.engine.nudge()
        try await waitUntil { try rig.ids() == ["n1", "gap1", "gap2"] }
        #expect(rig.ntfy.s.get.streams.count == 2 && rig.ntfy.s.get.streams[1].since == now - 30 - 60)
        await rig.engine.stop()
    }

    @Test func truncatedReplayMarksHistoryIncomplete() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a", "b"])
        rig.ntfy.s.with { $0.truncated = true; $0.history = [nev("a1", "a", now - 900), nev("a2", "a", now - 800), nev("b1", "b", now - 700)] }
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        #expect(try rig.store.channel(topic: "a")?.historyIncompleteBefore == now - 900)
        #expect(try rig.store.channel(topic: "b")?.historyIncompleteBefore == now - 700)
        await rig.engine.stop()
    }

    @Test func aTopicAddedLaterReplaysItsHistoryAndJoinsTheStream() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.ntfy.s.with { $0.history = [nev("a1", "a", now - 10), nev("c-old", "c", now - 9000)] }
        await rig.engine.start()
        try await waitUntil { try rig.ids() == ["a1"] }
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a", "c"])
        await rig.engine.topicsChanged()
        try await waitUntil("c history") { try rig.ids() == ["a1", "c-old"] }
        let s = rig.ntfy.s.get
        #expect(s.polls.last?.topics == ["c"] && s.polls.last?.since == "all")
        try await waitUntil { rig.ntfy.s.get.streams.last?.topics == ["a", "c"] }
        await rig.engine.stop()
    }

    @Test func journalGapsHistoryLossAndUnreadableEntries() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        // The relay only keeps from seq 5 (older ones aged out); seq 6 was sealed for a key we do not hold; 8 is missing.
        rig.relay.s.with { $0.oldestSeq = 5; $0.entries = [
            sealedEntry(seq: 5, id: "j5", topic: "a", time: now - 500), sealedEntry(seq: 6, id: "j6", topic: "a", time: now - 400, keyId: "other"),
            sealedEntry(seq: 7, id: "j7", topic: "a", time: now - 300), sealedEntry(seq: 9, id: "j9", topic: "a", time: now - 100),
        ] }
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        #expect(try rig.ids() == ["j5", "j7", "j9"])
        let l = try rig.store.ledger()
        #expect(l.contiguous == 7 && l.pending == [9])
        #expect(try rig.store.channel(topic: "a")?.historyIncompleteBefore == now - 500)
        try await waitUntil("receipts") { rig.relay.s.get.receiptCalls.last?.contiguous == 7 }
        // The missing 8 turns up in the journal later: the contiguous number moves on.
        rig.relay.s.with { $0.entries.append(sealedEntry(seq: 8, id: "j8", topic: "a", time: now - 200)) }
        await rig.engine.refresh()
        try await waitUntil("j8") { try rig.ids().contains("j8") }
        #expect(try rig.store.ledger().contiguous == 9)
        await rig.engine.stop()
    }

    @Test func extensionReceiptsAreForwardedToTheRelay() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.folder.receipts.with { $0 = [("r1", ReceiptFile(s: 4, e: "push4", at: now))] }
        await rig.engine.start()
        try await waitUntil { rig.relay.s.get.receiptCalls.flatMap(\.items).contains { $0.e == "push4" } }
        #expect(rig.folder.receipts.get.isEmpty)
        await rig.engine.stop()
    }

    @Test func receiptsThatCannotBeSentStayQueued() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "j1", topic: "a", time: now - 5)] }
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        try await waitUntil { !rig.relay.s.get.receiptCalls.isEmpty }
        rig.relay.reachable = false
        rig.folder.receipts.with { $0 = [("r9", ReceiptFile(s: 1, e: "push1", at: now))] }
        await rig.engine.importFolder()
        await rig.engine.flushReceipts()
        #expect(try rig.store.outbox(kind: "receipt").contains { $0.payload.contains("push1") })
        rig.relay.reachable = true
        await rig.engine.flushReceipts()
        #expect(try rig.store.outbox(kind: "receipt").isEmpty)
        await rig.engine.stop()
    }

    @Test func manyStreamEventsAreWrittenInBatches() async throws {
        let rig = try Rig()
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        await rig.engine.start()
        try await waitUntil { await rig.engine.state == .live }
        for i in 0..<500 { rig.ntfy.publish(nev("m\(i)", "a", now + i)) }
        try await waitUntil { try rig.store.inboxPage(limit: 1).rows.first?.eventId == "m499" && rig.store.channelSummaries().first?.total == 500 }
        let batches = rig.applied.get.filter { $0.inserted > 0 }
        #expect(batches.count < 500 && batches.map(\.inserted).reduce(0, +) == 500)
        await rig.engine.stop()
    }

    @Test func withoutARelayTheStreamStillRuns() async throws {
        let rig = try Rig(relayConfigured: false)
        try rig.store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        rig.ntfy.s.with { $0.history = [nev("n1", "a", now - 1)] }
        await rig.engine.start()
        try await waitUntil { try rig.ids() == ["n1"] }
        await rig.engine.stop()
    }
}
