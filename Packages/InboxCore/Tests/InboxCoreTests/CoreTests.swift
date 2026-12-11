import Foundation
import Testing
@testable import InboxCore

@Suite struct NtfyWireTests {
    @Test func parsesAFullMessage() throws {
        let line = #"""
        {"id":"a1","time":1800000000,"expires":1800003600,"event":"message","topic":"media","sequence_id":"job","title":"T","message":"M","priority":4,"tags":["tv"],"click":"https://x/","actions":[{"id":"1","action":"view","label":"Open","url":"https://x/","clear":true}],"attachment":{"name":"f.txt","size":12,"url":"https://x/f"},"future":{"a":1}}
        """#
        let e = try #require(NtfyEvent.parse(line: Data(line.utf8)))
        #expect(e.kind == .message && e.logicalId == "job" && e.priority == 4 && e.actions?.first?.clear == true)
        #expect(e.attachment?.size == 12)
    }

    @Test func toleratesWrongTypesAndOddEvents() throws {
        let odd = try #require(NtfyEvent.parse(line: Data(#"{"id":"b","time":"1800000000","topic":"t","priority":"5","tags":"nope","actions":[{"action":7}]}"#.utf8)))
        #expect(odd.time == 1800000000 && odd.priority == 5 && odd.tags == nil && odd.actions?.first?.isSupported == false)
        #expect(NtfyEvent.parse(line: Data("not json".utf8)) == nil)
        #expect(NtfyEvent.parse(line: Data(#"{"topic":"t"}"#.utf8)) == nil)
        #expect(NtfyEvent.parse(line: Data(#"{"id":"k","event":"keepalive","topic":"t","time":1}"#.utf8))?.kind == .keepalive)
        #expect(NtfyEvent.parse(line: Data(#"{"id":"d","event":"message_delete","topic":"t","time":1,"sequence_id":"s"}"#.utf8))?.kind == .delete)
        #expect(NtfyEvent.parse(line: Data(#"{"id":"d","event":"weird","topic":"t","time":1}"#.utf8))?.kind == .other("weird"))
    }

    @Test func originIsNormalised() {
        #expect(Identifiers.origin(of: " https://NTFY.Example.net/some/path ") == "https://ntfy.example.net")
        #expect(Identifiers.origin(of: "http://10.0.0.2:8080/") == "http://10.0.0.2:8080")
        #expect(Identifiers.origin(of: "ntfy.example.net") == nil)
        #expect(Identifiers.origin(of: "ftp://x") == nil)
    }
}

@Suite struct ComposeTests {
    @Test func localMuteAndRulesOnlyLower() {
        let none = RuleTable.standard
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "m", priority: 4, rules: none, now: 100)
            == LocalAdjustment(level: .timeSensitive, silent: false))
        // A rule can lower...
        var lowered = RuleTable.standard
        lowered.topics["m"] = TopicRules(priorities: ["4": RuleEntry(level: .active, sound: "default")])
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "m", priority: 4, rules: lowered, now: 100).level == .active)
        // ...but never raise.
        var raised = RuleTable.standard
        raised.topics["m"] = TopicRules(priorities: ["2": RuleEntry(level: .critical, sound: "urgent")])
        #expect(LocalPolicy.adjust(pushed: .passive, topic: "m", priority: 2, rules: raised, now: 100)
            == LocalAdjustment(level: .passive, silent: true))
        // Mute and `none` are silent.
        var muted = RuleTable.standard
        muted.topics["m"] = TopicRules(muteUntil: 200)
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "m", priority: 4, rules: muted, now: 100)
            == LocalAdjustment(level: .passive, silent: true))
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "m", priority: 4, rules: muted, now: 200).level == .timeSensitive)
        var off = RuleTable.standard
        off.defaults["3"] = RuleEntry(level: .none, sound: nil)
        #expect(LocalPolicy.adjust(pushed: .active, topic: "x", priority: 3, rules: off, now: 1).silent)
        // No snapshot: the relay's level stands.
        #expect(LocalPolicy.adjust(pushed: .critical, topic: "x", priority: 5, rules: nil, now: 1).level == .critical)
    }

    @Test func titleIsFoldedIntoTheBody() {
        #expect(NotificationText.body(title: "Plex", message: "Restarted", tags: nil, truncated: false) == "Plex\nRestarted")
        #expect(NotificationText.body(title: nil, message: "Only text", tags: nil, truncated: false) == "Only text")
        #expect(NotificationText.body(title: "Disk", message: nil, tags: ["warning", "unknown"], truncated: false) == "⚠️ Disk")
        #expect(NotificationText.body(title: "", message: "m", tags: ["tv"], truncated: true) == "📺 m\nMore at home")
        #expect(NotificationText.body(title: nil, message: nil, tags: nil, truncated: false) == "")
    }

    @Test func categoryIdsAreStableAndButtonsUnique() throws {
        let a = [NtfyAction(action: "view", label: "Open", url: "https://x"), NtfyAction(action: "http", label: "Restart", clear: true)]
        let one = try #require(ActionCategory(actions: a))
        let two = try #require(ActionCategory(actions: a))
        #expect(one == two && one.id.hasPrefix("a.") && one.id.count == 14)
        #expect(one.buttons.map(\.id) == ["\(one.id).0", "\(one.id).1"])
        let different = try #require(ActionCategory(actions: [NtfyAction(action: "view", label: "Open", url: "https://x", clear: true)]))
        #expect(different.id != one.id)
        // More than three buttons: the first three; broadcast is hidden; none usable: no category.
        let many = (0..<5).map { NtfyAction(action: "view", label: "B\($0)", url: "https://x") }
        #expect(ActionCategory(actions: many)?.buttons.count == 3)
        #expect(ActionCategory(actions: [NtfyAction(action: "broadcast", label: "B")]) == nil)
        #expect(ActionCategory(actions: nil) == nil)
    }

    @Test func everyHueMeetsContrastForAWhiteGlyph() {
        for i in 0..<Hue.count { #expect(Hue.contrastWithWhite(index: i) >= 3.0, "hue \(i)") }
        #expect(Hue.index(forTopic: "media") == Hue.index(forTopic: "media"))
        #expect((0..<Hue.count).contains(Hue.index(forTopic: "backup")))
    }

    @Test func topicsAreParsed() {
        #expect(Topics.parse("media, backup\nmedia bad/topic  ok_1") == ["media", "backup", "ok_1"])
        #expect(Topics.parse(String(repeating: "t", count: 65)).isEmpty)
        #expect(Topics.parse((0..<200).map { "t\($0)" }.joined(separator: " ")).count == 150)
    }
}

@Suite struct InboxItemsTests {
    static func file(_ id: String, topic: String = "t", logical: String? = nil, ts: Int, ev: String? = nil, title: String? = nil) -> EventFile {
        EventFile(
            s: nil, notificationId: Identifiers.notificationId(deviceId: "d", origin: "o", topic: topic, logicalId: logical ?? id),
            threadId: "th", at: ts * 1000,
            event: SealedEvent(e: id, t: topic, l: logical ?? id, ts: ts, ti: title, m: "m", lv: .active, ev: ev))
    }

    @Test func itemKeepsJournalSequence() {
        var items = InboxItems()
        items.apply(EventFile(s: 1051, notificationId: "n", threadId: "t", at: 5, event: SealedEvent(e: "e1", t: "x-test", l: "e1", ts: 1)))
        #expect(items.items.first?.seq == 1051)
    }

    @Test func redactionKeepsCredentialsOutOfTheSharedEvent() throws {
        let ac = [
            NtfyAction(action: "view", label: "Open", url: "https://x.example/a"),
            NtfyAction(action: "http", label: "Go", url: "https://x.example/b", headers: ["Authorization": "Bearer s3cret"], body: "{\"k\":\"s3cret\"}"),
        ]
        let (shared, secrets) = SealedEvent(e: "e1", t: "media", l: "l1", ts: 1, ac: ac).redactingActionSecrets()
        let json = String(decoding: try JSONEncoder().encode(shared), as: UTF8.self)
        #expect(!json.contains("s3cret"))
        #expect(shared.ac?.map(\.label) == ["Open", "Go"])
        #expect(shared.ac?[1].url == "https://x.example/b")
        #expect(secrets.count == 2)
        #expect(secrets[1].headers?["Authorization"] == "Bearer s3cret")
        #expect(secrets[1].body == "{\"k\":\"s3cret\"}")
        #expect(SealedEvent(e: "e2", t: "t", l: "l", ts: 1, ac: [ac[0]]).redactingActionSecrets().secrets.isEmpty)
    }

    @Test func keepsTheNewestRevision() {
        var items = InboxItems()
        let r1 = items.apply(Self.file("e1", logical: "job", ts: 10, title: "first"))
        #expect(r1)
        let r2 = items.apply(Self.file("e2", logical: "job", ts: 20, title: "second"))
        #expect(r2)
        let r3 = items.apply(Self.file("e0", logical: "job", ts: 5, title: "older"))
        #expect(!r3)
        let r4 = items.apply(Self.file("e2", logical: "job", ts: 20, title: "again"))
        #expect(!r4)
        #expect(items.items.count == 1 && items.items[0].title == "second")
    }

    @Test func aDeleteIsFinalForOlderRevisions() {
        var items = InboxItems()
        items.apply(Self.file("e1", logical: "job", ts: 10))
        let r5 = items.apply(Self.file("d1", logical: "job", ts: 30, ev: "delete"))
        #expect(r5)
        #expect(items.items.isEmpty)
        let r6 = items.apply(Self.file("e2", logical: "job", ts: 20))
        #expect(!r6)
        #expect(items.items.isEmpty)
        let r7 = items.apply(Self.file("e3", logical: "job", ts: 40))
        #expect(r7)
        #expect(items.items.count == 1)
    }

    @Test func twoTopicsMaySharePartsOfAnId() {
        var items = InboxItems()
        items.apply(Self.file("a", topic: "backup", logical: "job-1", ts: 10))
        items.apply(Self.file("b", topic: "media", logical: "job-1", ts: 11))
        #expect(items.items.count == 2)
        items.apply(Self.file("c", topic: "media", logical: "job-1", ts: 12, ev: "delete"))
        #expect(items.items.map(\.topic) == ["backup"])
    }

    @Test func clearMarksReadAndSortsNewestFirst() {
        var items = InboxItems()
        items.apply(Self.file("a", ts: 10))
        items.apply(Self.file("b", ts: 30))
        #expect(items.items.map(\.eventId) == ["b", "a"] && items.unreadCount == 2)
        items.apply(Self.file("c", logical: "a", ts: 31, ev: "clear"))
        #expect(items.unreadCount == 1)
    }
}

@Suite struct GatewayDTOTests {
    @Test func registrationWritesNullsTheContractExpects() throws {
        let reg = DeviceRegistration(
            revision: 3, appVersion: "1.0 (1)", bundleId: "b", name: nil, apple: nil,
            permissions: Permissions(alerts: true, timeSensitive: true), sealing: SealingRegistration(key: "k", keyId: "k1"),
            ntfyOrigin: "https://n", topics: ["a"], rules: .standard)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(reg)) as! [String: Any]
        #expect(json["apple"] is NSNull)
        #expect(json["name"] == nil)
        let rules = json["rules"] as! [String: Any]
        let defaults = rules["defaults"] as! [String: [String: Any]]
        #expect(defaults["1"]?["sound"] is NSNull && defaults["3"]?["sound"] as? String == "default")
        let back = try JSONDecoder().decode(DeviceRegistration.self, from: JSONEncoder().encode(reg))
        #expect(back == reg)
    }

    @Test func repliesDecodeLeniently() throws {
        let reply = try JSONDecoder().decode(RegistrationReply.self, from: Data(#"""
        {"applied":true,"revision":12,"accepted":["media"],"rejected":[{"topic":"x","reason":"denied"}],"highSeq":1,"serverTime":2,"extra":1}
        """#.utf8))
        #expect(reply.accepted == ["media"] && reply.rejected.first?.reason == "denied")
        let err = try JSONDecoder().decode(RelayErrorBody.self, from: Data(#"{"error":{"code":"unprocessable","reason":"origin_mismatch"}}"#.utf8))
        #expect(err.error.reason == "origin_mismatch")
    }

    @Test func envelopeReadsUserInfo() {
        let info: [AnyHashable: Any] = ["aps": ["alert": ["body": "New notification"]], "v": 1, "s": 42, "k": "k1", "n": "nn", "c": "cc"]
        #expect(PushEnvelope(userInfo: info) == PushEnvelope(s: 42, k: "k1", n: "nn", c: "cc"))
        #expect(PushEnvelope(userInfo: ["aps": [:]]) == nil)
    }
}
