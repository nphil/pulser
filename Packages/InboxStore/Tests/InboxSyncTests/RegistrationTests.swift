import Foundation
import Testing
import InboxCore
import InboxStore
@testable import InboxSync

final class DeviceBox: @unchecked Sendable {
    let d = Locked(RegistrationDevice(
        appVersion: "1", bundleId: "b", name: "Phone", apple: AppleRegistration(token: "tok1", environment: "production"),
        permissions: Permissions(alerts: true, timeSensitive: true), sealing: SealingRegistration(key: "k", keyId: "k1"), ntfyOrigin: ntfyOrigin))
}

@Suite struct RegistrationTests {
    func make(store: InboxStore? = nil, relay: FakeRelay = FakeRelay(), box: DeviceBox = DeviceBox()) throws -> (RegistrationCoordinator, InboxStore, FakeRelay, DeviceBox) {
        let st = try store ?? InboxStore.inMemory()
        return (RegistrationCoordinator(store: st, relay: relay, device: { box.d.get }, clock: { now }), st, relay, box)
    }

    @Test func firstRegistrationThenNothingUntilSomethingChanges() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a", "b"])
        #expect(await c.isPending())
        #expect(await c.reconcile() == .registered(accepted: ["a", "b"], rejected: []))
        #expect(relay.s.get.registrations.map(\.revision) == [1])
        #expect(!(await c.isPending()))
        #expect(await c.reconcile() == .upToDate)
        #expect(relay.s.get.registrations.count == 1)
        // A new topic goes out with the next revision.
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a", "b", "c"])
        #expect(await c.reconcile() == .registered(accepted: ["a", "b", "c"], rejected: []))
        #expect(relay.s.get.registrations.map(\.revision) == [1, 2])
    }

    @Test func aChangeMadeAwayIsQueuedAndSentWhenHomeReturns() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        _ = await c.reconcile()
        relay.reachable = false
        let id = try #require(try store.channel(topic: "a")?.id)
        try store.updateChannel(id: id, ChannelEdit(muteUntil: .some(now + 3600)))
        #expect(await c.reconcile() == .queued)
        #expect(await c.isPending())
        #expect(relay.s.get.registrations.count == 1)
        relay.reachable = true
        guard case .registered = await c.reconcile() else { Issue.record("not sent"); return }
        let sent = try #require(relay.s.get.registrations.last)
        #expect(sent.revision == 2 && sent.rules.topics["a"]?.muteUntil == now + 3600)
        #expect(!(await c.isPending()))
    }

    @Test func rulesGoOutWithTheirRevisionAndEndedMutesDoNot() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a", "b"])
        let a = try #require(try store.channel(topic: "a")?.id), b = try #require(try store.channel(topic: "b")?.id)
        try store.updateChannel(id: a, ChannelEdit(muteUntil: .some(now - 5), priorityRules: [3: RuleEntry(level: .passive, sound: nil)]))
        try store.updateChannel(id: b, ChannelEdit(muteUntil: .some(now - 5)))
        _ = await c.reconcile()
        let reg = try #require(relay.s.get.registrations.last)
        #expect(reg.rules.topics.keys.sorted() == ["a"] && reg.rules.topics["a"]?.muteUntil == nil)
        let table = try await c.currentRules(defaults: RuleTable.builtIn)
        #expect(table.topics == reg.rules.topics)
    }

    @Test func tokenChangePermissionOffAndKeyChangeEachRegisterAgain() async throws {
        let (c, store, relay, box) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        _ = await c.reconcile()
        box.d.with { $0.apple = AppleRegistration(token: "tok2", environment: "production") }
        _ = await c.reconcile()
        box.d.with { $0.permissions = Permissions(alerts: false, timeSensitive: false) }
        _ = await c.reconcile()
        box.d.with { $0.apple = nil }
        _ = await c.reconcile()
        let regs = relay.s.get.registrations
        #expect(regs.map(\.revision) == [1, 2, 3, 4])
        #expect(regs[1].apple?.token == "tok2" && regs[2].permissions.alerts == false && regs[3].apple == nil)
    }

    @Test func reinstallContinuesAboveTheRelaysRevision() async throws {
        let relay = FakeRelay()
        relay.s.with { $0.storedRevision = 7 }
        let (c, store, _, _) = try make(relay: relay)
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        guard case .registered = await c.reconcile() else { Issue.record("not registered"); return }
        #expect(relay.s.get.registrations.map(\.revision) == [1, 8])
        #expect(try await c.state().revision == 8)
    }

    @Test func aFreshRelayRecordResetsTheSequenceCount() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        try store.recordSeqs([1, 2, 3, 4, 5])
        relay.s.with { $0.entries = [sealedEntry(seq: 1, id: "x", topic: "a", time: now)] }
        _ = await c.reconcile()
        #expect(try store.ledger().contiguous == 1)
    }

    @Test func refusalIsReportedAndRetriedOnlyOnTheNextPass() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        relay.s.with { $0.registerStatus = 400 }
        #expect(await c.reconcile() == .failed("bad"))
        relay.s.with { $0.registerStatus = nil }
        guard case .registered = await c.reconcile() else { Issue.record("not sent"); return }
    }

    @Test func notConfiguredWithoutDeviceFactsOrRelay() async throws {
        let st = try InboxStore.inMemory()
        let none = RegistrationCoordinator(store: st, relay: nil, device: { nil })
        #expect(await none.reconcile() == .notConfigured)
        let noDevice = RegistrationCoordinator(store: st, relay: FakeRelay(), device: { nil })
        #expect(await noDevice.reconcile() == .notConfigured)
    }

    @Test func overlappingRequestsRunOneMorePassNotTwoAtOnce() async throws {
        let (c, store, relay, _) = try make()
        try store.setSubscribed(origin: ntfyOrigin, topics: ["a"])
        async let one = c.reconcile()
        async let two = c.reconcile()
        _ = await (one, two)
        #expect(relay.s.get.registrations.count == 1)
    }
}

@Suite struct AttachmentCoordinatorTests {
    final class Env: @unchecked Sendable {
        let store: InboxStore
        let downloader = FakeDownloader()
        let policy = Locked(AttachmentPolicy(atHome: true, setting: .always, loadOtherSites: false, ntfyOrigin: ntfyOrigin))
        let removed = Locked<[String]>([])
        let coordinator: AttachmentCoordinator
        init(maxActive: Int = 3) throws {
            store = try InboxStore.inMemory()
            let p = policy, r = removed
            coordinator = AttachmentCoordinator(store: store, downloader: downloader, policy: { p.get }, removeFile: { path in r.with { $0.append(path) } }, maxActive: maxActive, clock: { now })
        }
        func arrive(_ id: String, _ a: NtfyAttachment) throws -> Int64 {
            let e = InboxEvent(eventId: id, topic: "t", logicalId: id, kind: .message, time: now - 5, attachment: a, via: .stream, notificationId: id, receivedAt: now)
            return try store.apply([e], origin: ntfyOrigin, now: now).newMessageIds[0]
        }
        func state(_ id: Int64) throws -> AttachmentState? { try store.attachment(messageId: id)?.state }
    }

    let ours = NtfyAttachment(name: "scan.pdf", type: "application/pdf", size: 1000, expires: now + 1000, url: ntfyOrigin + "/file/abc")

    @Test func atHomeAFileOnTheServerStartsAutomaticallyWithCredentials() async throws {
        let env = try Env()
        let id = try env.arrive("e1", ours)
        await env.coordinator.scan()
        #expect(env.downloader.started.get.map(\.withCredentials) == [true])
        #expect(env.downloader.started.get[0].path == "Attachments/e1/scan.pdf" && env.downloader.started.get[0].url.absoluteString == ours.url)
        #expect(try env.state(id) == .downloading)
        await env.coordinator.scan()
        #expect(env.downloader.started.get.count == 1)
        await env.coordinator.finished(messageId: id, path: "Attachments/e1/scan.pdf", result: .success(bytes: 1000))
        let info = try #require(try env.store.attachment(messageId: id))
        #expect(info.state == .ready && info.path == "Attachments/e1/scan.pdf" && info.bytes == 1000)
    }

    @Test func awayItWaitsThenStartsWhenHomeReturns() async throws {
        let env = try Env()
        env.policy.with { $0.atHome = false }
        let id = try env.arrive("e1", ours)
        await env.coordinator.scan()
        #expect(try env.state(id) == .waitingForHome && env.downloader.started.get.isEmpty)
        #expect(await env.coordinator.request(messageId: id) == .waitForHome)
        env.policy.with { $0.atHome = true }
        await env.coordinator.scan()
        #expect(try env.state(id) == .downloading && env.downloader.started.get.count == 1)
    }

    @Test func settingsAndOtherSitesDecideWhatIsAutomatic() async throws {
        let env = try Env()
        env.policy.with { $0.setting = .under25MB }
        let big = try env.arrive("big", NtfyAttachment(name: "v.mp4", size: AutoDownload.limitBytes + 1, url: ntfyOrigin + "/file/v"))
        let other = try env.arrive("other", NtfyAttachment(name: "o.png", size: 10, url: "https://files.example.org/o.png"))
        await env.coordinator.scan()
        #expect(try env.state(big) == .notDownloaded && env.state(other) == .notDownloaded && env.downloader.started.get.isEmpty)
        // A tap fetches either; the other site's file goes without the token.
        #expect(await env.coordinator.request(messageId: big) == .start(sendCredentials: true))
        #expect(await env.coordinator.request(messageId: other) == .start(sendCredentials: false))
        #expect(env.downloader.started.get.map(\.withCredentials) == [true, false])
    }

    @Test func expiredFilesAreMarkedAndNeverFetched() async throws {
        let env = try Env()
        let id = try env.arrive("e1", NtfyAttachment(name: "a", expires: now - 1, url: ntfyOrigin + "/file/a"))
        #expect(try env.state(id) == .expired)
        await env.coordinator.scan()
        #expect(await env.coordinator.request(messageId: id) == nil && env.downloader.started.get.isEmpty)
        // One that expires while waiting.
        env.policy.with { $0.atHome = false }
        let w = try env.arrive("e2", NtfyAttachment(name: "b", expires: now + 5, url: ntfyOrigin + "/file/b"))
        await env.coordinator.scan()
        #expect(try env.state(w) == .waitingForHome)
        try env.store.expireAttachments(now: now + 10)
        #expect(try env.state(w) == .expired)
    }

    @Test func failureCanBeRetriedAndCancelReturnsToIdle() async throws {
        let env = try Env()
        env.policy.with { $0.setting = .onlyOnTap }
        let id = try env.arrive("e1", ours)
        await env.coordinator.scan()
        #expect(try env.state(id) == .notDownloaded)
        _ = await env.coordinator.request(messageId: id)
        await env.coordinator.finished(messageId: id, path: "p", result: .failure("timed out"))
        let info = try #require(try env.store.attachment(messageId: id))
        #expect(info.state == .failed && info.error == "timed out")
        _ = await env.coordinator.request(messageId: id)
        #expect(env.downloader.started.get.count == 2)
        #expect(try env.state(id) == .downloading)
        await env.coordinator.cancel(messageId: id)
        #expect(env.downloader.cancelled.get == [id])
        #expect(try env.state(id) == .notDownloaded)
    }

    @Test func aFileForADeletedMessageIsRemovedFromDisk() async throws {
        let env = try Env()
        let id = try env.arrive("e1", ours)
        await env.coordinator.scan()
        try env.store.deleteMessage(id: id)
        await env.coordinator.finished(messageId: id, path: "Attachments/e1/scan.pdf", result: .success(bytes: 5))
        #expect(env.removed.get == ["Attachments/e1/scan.pdf"])
    }

    @Test func atMostMaxActiveRunTogetherAndTheRestFollow() async throws {
        let env = try Env(maxActive: 2)
        let ids = try (1...4).map { try env.arrive("e\($0)", NtfyAttachment(name: "f\($0)", size: 1, url: ntfyOrigin + "/file/\($0)")) }
        await env.coordinator.scan()
        #expect(env.downloader.started.get.count == 2)
        let first = env.downloader.started.get[0]
        await env.coordinator.finished(messageId: first.messageId, path: first.path, result: .success(bytes: 1))
        #expect(env.downloader.started.get.count == 3)
        _ = ids
    }
}
