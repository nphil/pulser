import Foundation
import Testing
@testable import InboxCore

/// A tiny reference store: applies `RevisionPolicy` the way the database does, to test the rules end to end.
struct Model {
    struct Row: Equatable { var eventId: String; var time: Int; var seq: Int?; var deleted: Bool; var read: Bool; var title: String? }
    var rows: [String: Row] = [:]

    static func key(_ e: InboxEvent) -> String { e.topic + "\n" + e.logicalId }

    @discardableResult
    mutating func apply(_ e: InboxEvent) -> RevisionAction {
        let key = Self.key(e)
        let cur = rows[key].map { StoredRevision(eventId: $0.eventId, time: $0.time, seq: $0.seq, deleted: $0.deleted, read: $0.read) }
        let action = RevisionPolicy.decide(current: cur, incoming: e)
        switch action {
        case .insert, .replace, .revive:
            rows[key] = Row(eventId: e.eventId, time: e.time, seq: e.seq, deleted: false, read: false, title: e.title)
        case .tombstone:
            rows[key] = Row(eventId: e.eventId, time: e.time, seq: e.seq, deleted: true, read: true, title: nil)
        case .markRead: rows[key]?.read = true
        case .ignore: break
        }
        return action
    }

    var visible: [Row] { rows.values.filter { !$0.deleted }.sorted { $0.time > $1.time } }
    var unread: Int { visible.filter { !$0.read }.count }
}

func ev(
    _ id: String, topic: String = "t", logical: String? = nil, time: Int, kind: EventKind = .message, title: String? = nil, seq: Int? = nil
) -> InboxEvent {
    InboxEvent(eventId: id, topic: topic, logicalId: logical ?? id, kind: kind, time: time, title: title, seq: seq)
}

@Suite struct RevisionTests {
    @Test func newestRevisionWinsAndOlderNeverOverwrites() {
        var m = Model()
        #expect(m.apply(ev("e1", logical: "job", time: 10, title: "first")) == .insert)
        #expect(m.apply(ev("e2", logical: "job", time: 20, title: "second")) == .replace)
        #expect(m.apply(ev("e0", logical: "job", time: 5, title: "older")) == .ignore(.stale))
        #expect(m.apply(ev("e2", logical: "job", time: 20, title: "again")) == .ignore(.duplicate))
        #expect(m.visible.count == 1 && m.visible[0].title == "second")
    }

    @Test func anUpdateIsUnreadAgain() {
        var m = Model()
        m.apply(ev("a", logical: "j", time: 1))
        m.apply(ev("c", logical: "j", time: 2, kind: .clear))
        #expect(m.unread == 0)
        m.apply(ev("b", logical: "j", time: 3))
        #expect(m.unread == 1)
    }

    @Test func noResurrectionAfterDelete() {
        var m = Model()
        m.apply(ev("e1", logical: "job", time: 10))
        #expect(m.apply(ev("d1", logical: "job", time: 30, kind: .delete)) == .tombstone)
        #expect(m.visible.isEmpty)
        // An update published before the delete, replayed after it: gone for good.
        #expect(m.apply(ev("e2", logical: "job", time: 20)) == .ignore(.deletedLater))
        #expect(m.apply(ev("e1", logical: "job", time: 10)) == .ignore(.deletedLater))
        // Same second as the delete: still older or equal, still gone.
        #expect(m.apply(ev("e4", logical: "job", time: 30)) == .ignore(.deletedLater))
        #expect(m.visible.isEmpty)
        // A real new message under the same id, after the delete, shows.
        #expect(m.apply(ev("e3", logical: "job", time: 40)) == .revive)
        #expect(m.visible.count == 1)
    }

    @Test func aDeleteBeforeItsMessageStillBlocksIt() {
        var m = Model()
        #expect(m.apply(ev("d1", logical: "job", time: 30, kind: .delete)) == .tombstone)
        #expect(m.apply(ev("e1", logical: "job", time: 10)) == .ignore(.deletedLater))
        #expect(m.visible.isEmpty)
    }

    @Test func aDeleteOlderThanTheHeldRevisionIsIgnored() {
        var m = Model()
        m.apply(ev("e2", logical: "job", time: 50))
        #expect(m.apply(ev("d1", logical: "job", time: 30, kind: .delete)) == .ignore(.stale))
        #expect(m.visible.count == 1)
        // A repeated delete is a duplicate; a later one moves the marker.
        m.apply(ev("d2", logical: "job", time: 60, kind: .delete))
        #expect(m.apply(ev("d2", logical: "job", time: 60, kind: .delete)) == .ignore(.duplicate))
        #expect(m.apply(ev("d3", logical: "job", time: 70, kind: .delete)) == .tombstone)
    }

    @Test func twoTopicsMayShareASequenceId() {
        var m = Model()
        m.apply(ev("a", topic: "backup", logical: "job-1", time: 10))
        m.apply(ev("b", topic: "media", logical: "job-1", time: 11))
        #expect(m.visible.count == 2)
        m.apply(ev("c", topic: "media", logical: "job-1", time: 12, kind: .delete))
        #expect(m.rows.values.filter { !$0.deleted }.map(\.eventId) == ["a"])
    }

    @Test func clearMarksReadOnlyWhatItCovers() {
        var m = Model()
        m.apply(ev("a", time: 10))
        m.apply(ev("b", time: 30))
        #expect(m.unread == 2)
        #expect(m.apply(ev("c1", logical: "a", time: 31, kind: .clear)) == .markRead)
        #expect(m.apply(ev("c1", logical: "a", time: 31, kind: .clear)) == .ignore(.noEffect))
        #expect(m.unread == 1)
        // A clear older than the held revision does not touch it; a clear for nothing does nothing.
        #expect(m.apply(ev("c2", logical: "b", time: 20, kind: .clear)) == .ignore(.noEffect))
        #expect(m.apply(ev("c3", logical: "nothing", time: 40, kind: .clear)) == .ignore(.noTarget))
        #expect(m.unread == 1)
    }

    @Test func sameSecondRevisionsAreOrderedBySequenceWhenKnown() {
        var m = Model()
        m.apply(ev("a", logical: "j", time: 10, seq: 5))
        #expect(m.apply(ev("b", logical: "j", time: 10, seq: 4)) == .ignore(.stale))
        #expect(m.apply(ev("c", logical: "j", time: 10, seq: 6)) == .replace)
        #expect(m.apply(ev("d", logical: "j", time: 10)) == .replace)
    }

    @Test func replayOrderDoesNotChangeTheOutcome() {
        let events = [
            ev("e1", logical: "j", time: 10, title: "one"), ev("e2", logical: "j", time: 20, title: "two"),
            ev("d", logical: "j", time: 25, kind: .delete), ev("e3", logical: "j", time: 30, title: "three"),
        ]
        var forward = Model()
        events.forEach { forward.apply($0) }
        var reversed = Model()
        events.reversed().forEach { reversed.apply($0) }
        #expect(forward.visible.map(\.title) == ["three"])
        #expect(reversed.visible.map(\.title) == ["three"])
    }
}

@Suite struct InboxEventTests {
    @Test func streamEventsOfEveryKind() throws {
        func parse(_ json: String) -> InboxEvent? {
            NtfyEvent.parse(line: Data(json.utf8)).flatMap {
                InboxEvent(ntfy: $0, origin: "https://n", deviceId: "d", via: .stream, receivedAt: 5)
            }
        }
        let m = try #require(parse(#"{"id":"a","time":10,"event":"message","topic":"t","sequence_id":"s","title":"T","message":"M","priority":9,"tags":["x"]}"#))
        #expect(m.kind == .message && m.logicalId == "s" && m.priority == 3 && m.title == "T" && m.level == .active)
        #expect(m.notificationId == Identifiers.notificationId(deviceId: "d", origin: "https://n", topic: "t", logicalId: "s"))
        let d = try #require(parse(#"{"id":"b","time":11,"event":"message_delete","topic":"t","sequence_id":"s","message":"ignored"}"#))
        #expect(d.kind == .delete && d.message == nil && d.logicalId == "s")
        let c = try #require(parse(#"{"id":"c","time":12,"event":"message_clear","topic":"t","sequence_id":"s"}"#))
        #expect(c.kind == .clear)
        for noise in [
            #"{"id":"k","event":"keepalive","topic":"t","time":1}"#, #"{"id":"o","event":"open","topic":"t","time":1}"#,
            #"{"id":"p","event":"poll_request","topic":"t","time":1}"#, #"{"id":"w","event":"weird","topic":"t","time":1}"#,
            #"{"id":"n","event":"message","time":1}"#,
        ] { #expect(parse(noise) == nil, "\(noise)") }
    }

    @Test func streamLevelFollowsTheLocalRules() throws {
        var rules = RuleTable.standard
        rules.topics["t"] = TopicRules(priorities: ["4": RuleEntry(level: .none, sound: nil)])
        let e = try #require(NtfyEvent.parse(line: Data(#"{"id":"a","time":1,"topic":"t","priority":4}"#.utf8)))
        #expect(InboxEvent(ntfy: e, origin: "o", deviceId: "d", via: .stream, receivedAt: 0, rules: rules)?.level == .passive)
        #expect(InboxEvent(ntfy: e, origin: "o", deviceId: "d", via: .stream, receivedAt: 0)?.level == .timeSensitive)
    }

    @Test func pushFileAndJournalShareOneShape() {
        let sealed = SealedEvent(e: "e", t: "t", l: "l", ts: 5, ti: "T", m: "M", p: 4, lv: .timeSensitive, la: true, tr: true, ev: nil)
        let file = EventFile(s: 42, notificationId: "nid", threadId: "th", at: 7000, event: sealed)
        let a = InboxEvent(file: file)
        #expect(a.seq == 42 && a.via == .push && a.late && a.truncated && a.level == .timeSensitive && a.receivedAt == 7000)
        let deleted = InboxEvent(sealed: SealedEvent(e: "x", t: "t", l: "l", ts: 6, ev: "delete"), seq: 43, notificationId: "n", via: .journal, receivedAt: 1)
        #expect(deleted.kind == .delete && deleted.via == .journal)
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
        #expect(secrets.count == 2 && secrets[1].headers?["Authorization"] == "Bearer s3cret")
        #expect(SealedEvent(e: "e2", t: "t", l: "l", ts: 1, ac: [ac[0]]).redactingActionSecrets().secrets.isEmpty)
    }
}

@Suite struct BundlingTests {
    @Test func runsOfOneChannel() {
        let keys = ["a", "a", "b", "a", "a", "a", "c"]
        #expect(Bundling.runs(keys, key: { $0 }) == [0..<2, 2..<3, 3..<6, 6..<7])
        #expect(Bundling.runs(keys, key: { $0 }, maxRun: 2) == [0..<2, 2..<3, 3..<5, 5..<6, 6..<7])
        #expect(Bundling.runs([String](), key: { $0 }).isEmpty)
    }

    @Test func daysSplitAtLocalMidnight() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let now = Int(cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15))!.timeIntervalSince1970)
        func t(_ d: Int, _ h: Int) -> Int { Int(cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!.timeIntervalSince1970) }
        let times = [t(11, 14), t(11, 0), t(10, 23), t(10, 1), t(8, 12)]
        let sections = DaySections.group(times: times, now: now, calendar: cal)
        #expect(sections.map(\.range) == [0..<2, 2..<4, 4..<5])
        #expect(sections.map(\.label) == [.today, .yesterday, .date(t(8, 0))])
        #expect(DaySections.group(times: [], now: now, calendar: cal).isEmpty)
    }
}

@Suite struct HueTests {
    @Test func twelveDistinctNamedHuesThatCarryAWhiteGlyph() {
        #expect(Hue.names.count == Hue.count && Set(Hue.names).count == Hue.count)
        var hexes = Set<String>()
        for i in 0..<Hue.count {
            #expect(Hue.contrastWithWhite(index: i) >= 3.0, "hue \(i)")
            hexes.insert(Hue.hex(index: i))
            #expect(Hue.index(named: Hue.name(index: i)) == i)
        }
        #expect(hexes.count == 12)
        #expect(Hue.index(named: "nope") == nil)
        #expect(Hue.name(index: -1) == Hue.names[11] && Hue.name(index: 13) == Hue.names[1])
        // Neighbouring hues differ enough to tell apart: at least 25 degrees of hue each, by construction 30.
        for i in 0..<Hue.count {
            let a = Hue.rgb(index: i), b = Hue.rgb(index: (i + 1) % Hue.count)
            let d = abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
            #expect(d > 0.1, "hues \(i) and \(i + 1) too close")
        }
    }

    @Test func hexMatchesTheTileColour() {
        #expect(Hue.hex(index: 0).count == 7 && Hue.hex(index: 0).hasPrefix("#"))
        let c = Hue.rgb(index: 5)
        #expect(Hue.hex(index: 5) == String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())))
    }
}

@Suite struct AttachmentRuleTests {
    // Ported from ntfy-ios (MIT) `NotificationTests`: zero expiry is missing, name falls back to the address, expiry check.
    @Test func zeroExpiryIsMissingAndSizesDecode() throws {
        let a = try JSONDecoder().decode(NtfyAttachment.self, from: Data(#"{"name":"photo.jpg","type":"image/jpeg","size":"2048","expires":0,"url":"https://e/f/photo.jpg"}"#.utf8))
        #expect(a.size == 2048 && a.expires == nil && AttachmentRules.isImage(a))
    }

    @Test func nameFallsBackToTheAddress() {
        let a = NtfyAttachment(name: " ", url: "https://example.com/a/b.png")
        #expect(AttachmentRules.displayName(a) == "b.png" && AttachmentRules.isImage(a))
        #expect(AttachmentRules.displayName(NtfyAttachment()) == "attachment")
    }

    @Test func expiry() {
        let expired = NtfyAttachment(name: "a", expires: 999, url: "https://x/a")
        let valid = NtfyAttachment(name: "a", expires: 1001, url: "https://x/a")
        #expect(AttachmentRules.isExpired(expired, now: 1000) && !AttachmentRules.isExpired(valid, now: 1000))
        #expect(!AttachmentRules.isExpired(NtfyAttachment(name: "a"), now: 1000))
        #expect(AttachmentRules.initialState(expired, now: 1000) == .expired && AttachmentRules.initialState(valid, now: 1000) == .notDownloaded)
    }

    @Test func kindsFromTypeAndName() {
        func k(_ type: String?, _ name: String) -> AttachmentKind { AttachmentRules.kind(NtfyAttachment(name: name, type: type)) }
        #expect(k("image/jpeg", "x") == .image && k("image/gif", "x") == .gif && k("video/mp4", "x") == .video)
        #expect(k("audio/mpeg", "x") == .audio && k("application/pdf", "x") == .pdf && k("text/plain; charset=utf-8", "x") == .text)
        #expect(k(nil, "Report.PDF") == .pdf && k(nil, "app.log") == .text && k(nil, "a.docx") == .document && k(nil, "a.zip") == .archive)
        #expect(k("application/octet-stream", "blob") == .other && k(nil, "noext") == .other)
        #expect(AttachmentKind.image.isMedia && !AttachmentKind.pdf.isMedia)
    }

    @Test func contentOutranksTheDeclaredType() {
        #expect(AttachmentRules.sniff(prefix: Data([0x89, 0x50, 0x4E, 0x47, 0, 0])) == .image)
        #expect(AttachmentRules.sniff(prefix: Data("%PDF-1.7".utf8)) == .pdf)
        #expect(AttachmentRules.sniff(prefix: Data("GIF89a".utf8)) == .gif)
        #expect(AttachmentRules.sniff(prefix: Data([0, 0, 0, 0x18] + Array("ftypisom".utf8))) == .video)
        #expect(AttachmentRules.sniff(prefix: Data("just text".utf8)) == nil)
        #expect(AttachmentRules.resolve(declared: .text, sniffed: .image) == .image)
        #expect(AttachmentRules.resolve(declared: .document, sniffed: .archive) == .document)
        #expect(AttachmentRules.resolve(declared: .text, sniffed: nil) == .text)
    }

    @Test func fileNamesCannotEscapeTheirFolder() {
        #expect(AttachmentRules.safeFileName("../../etc/passwd") == "passwd")
        #expect(AttachmentRules.safeFileName("a\\b\\c.txt") == "c.txt")
        #expect(AttachmentRules.safeFileName("..hidden") == "hidden")
        #expect(AttachmentRules.safeFileName("   ") == "file" && AttachmentRules.safeFileName("") == "file" && AttachmentRules.safeFileName("/") == "file")
        #expect(AttachmentRules.safeFileName("a:b\u{0}c\u{7}.txt") == "abc.txt")
        let long = AttachmentRules.safeFileName(String(repeating: "x", count: 300) + ".pdf")
        #expect(long.utf8.count <= 100 && long.hasSuffix(".pdf"))
        #expect(AttachmentRules.relativePath(eventId: "ab/../c", name: "../x.png") == "Attachments/ab____c/x.png")
    }

    @Test func credentialsGoOnlyToTheExactOrigin() {
        let origin = "https://ntfy.example.net"
        #expect(AttachmentRules.sendsCredentials(url: "https://ntfy.example.net/file/a", ntfyOrigin: origin))
        #expect(AttachmentRules.sendsCredentials(url: "https://NTFY.example.net/file/a", ntfyOrigin: origin + "/"))
        #expect(!AttachmentRules.sendsCredentials(url: "http://ntfy.example.net/file/a", ntfyOrigin: origin))
        #expect(!AttachmentRules.sendsCredentials(url: "https://ntfy.example.net:8443/file/a", ntfyOrigin: origin))
        #expect(!AttachmentRules.sendsCredentials(url: "https://ntfy.example.net.evil.com/file/a", ntfyOrigin: origin))
        #expect(!AttachmentRules.sendsCredentials(url: "https://other.example.net/file/a", ntfyOrigin: origin))
        #expect(!AttachmentRules.sendsCredentials(url: "https://ntfy.example.net/file/a", ntfyOrigin: nil))
        #expect(!AttachmentRules.sendsCredentials(url: "not a url", ntfyOrigin: origin))
    }

    @Test func downloadDecisions() {
        let origin = "https://ntfy.example.net"
        func d(_ a: NtfyAttachment, home: Bool = true, _ s: AutoDownload = .always, other: Bool = false, manual: Bool = false) -> DownloadDecision {
            AttachmentRules.decide(a, now: 100, atHome: home, setting: s, loadOtherSites: other, ntfyOrigin: origin, manual: manual)
        }
        let ours = NtfyAttachment(name: "f", size: 1000, expires: 500, url: origin + "/file/abc")
        #expect(d(ours) == .start(sendCredentials: true))
        #expect(d(ours, home: false) == .waitForHome)
        #expect(d(ours, home: false, manual: true) == .waitForHome)
        #expect(d(ours, .onlyOnTap) == .manual && d(ours, .onlyOnTap, manual: true) == .start(sendCredentials: true))
        let big = NtfyAttachment(name: "f", size: AutoDownload.limitBytes + 1, url: origin + "/file/abc")
        #expect(d(big, .under25MB) == .manual && d(big, .always) == .start(sendCredentials: true))
        #expect(d(NtfyAttachment(name: "f", url: origin + "/file/abc"), .under25MB) == .manual)
        #expect(d(NtfyAttachment(name: "f", size: 5, expires: 99, url: origin + "/file/abc")) == .expired)
        #expect(d(NtfyAttachment(name: "f", size: 5)) == .unavailable && d(NtfyAttachment(name: "f", url: "ftp://x/y")) == .unavailable)
        // Other sites: tap only, never with the token, and not tied to being home.
        let elsewhere = NtfyAttachment(name: "f", size: 5, url: "https://files.example.org/f")
        #expect(d(elsewhere) == .manual && d(elsewhere, home: false, manual: true) == .start(sendCredentials: false))
        #expect(d(elsewhere, other: true) == .start(sendCredentials: false) && d(elsewhere, .onlyOnTap, other: true) == .manual)
    }

    @Test func stateHelpers() {
        #expect(AttachmentState.failed.canStart && AttachmentState.waitingForHome.canStart && !AttachmentState.ready.canStart)
        #expect(AttachmentState.downloading.canCancel && AttachmentState.ready.hasFile && !AttachmentState.expired.canStart)
    }
}

@Suite struct EmojiPortTests {
    // Ported from ntfy-ios (MIT) `HelpersTests`: emoji tags are split from plain tags.
    @Test func emojiTagsAreSplitFromPlainTags() {
        let tags = ["tada", "backup"]
        #expect(EmojiTags.emojis(in: tags) == ["🎉"])
        #expect(tags.filter { EmojiTags.emojis(in: [$0]).isEmpty } == ["backup"])
    }
}

@Suite struct SyncPlanTests {
    @Test func ledgerAdvancesOnlyOverGaplessRuns() {
        var l = SeqLedger()
        l.record(1); l.record(3); l.record(4)
        #expect(l.contiguous == 1 && l.pending == [3, 4])
        l.record(2)
        #expect(l.contiguous == 4 && l.pending.isEmpty)
        l.record(2); l.record(4)
        #expect(l.contiguous == 4 && l.pending.isEmpty)
        l.record(9)
        l.skip(to: 7)
        #expect(l.contiguous == 7 && l.pending == [9])
        l.record(8)
        #expect(l.contiguous == 9)
        #expect(try! JSONDecoder().decode(SeqLedger.self, from: JSONEncoder().encode(l)) == l)
    }

    @Test func historyLostWhenTheJournalNoLongerStartsAtTheCursor() {
        #expect(JournalPlan.historyLost(after: 10, oldestSeq: 50))
        #expect(!JournalPlan.historyLost(after: 49, oldestSeq: 50))
        #expect(!JournalPlan.historyLost(after: 0, oldestSeq: 1))
        #expect(!JournalPlan.historyLost(after: 5, oldestSeq: nil))
    }

    @Test func oneStreamStartsAtTheOldestCursorMinusTheOverlap() {
        let now = 1_000_000
        let p = StreamPlan.plan(topics: ["a", "b", "c"], cursors: ["a": now - 500, "b": now - 100], now: now)
        #expect(p.since == now - 500 - 60 && p.newTopics == ["c"] && p.outOfWindow.isEmpty)
        #expect(p.windowStart == now - 7 * 86400)
        // A cursor older than the window: start at the window and report the topic.
        let old = StreamPlan.plan(topics: ["a", "b"], cursors: ["a": now - 9 * 86400, "b": now - 10], now: now)
        #expect(old.since == now - 7 * 86400 && old.outOfWindow == ["a"] && old.newTopics.isEmpty)
        // Nothing known: since is now and every topic is new.
        let fresh = StreamPlan.plan(topics: ["a"], cursors: [:], now: now)
        #expect(fresh.newTopics == ["a"] && fresh.since == now - 60)
    }
}

@Suite struct RegistrationPlanTests {
    static func registration(token: String? = "t1", alerts: Bool = true, rules: RuleTable = .standard, topics: [String] = ["a"]) -> DeviceRegistration {
        DeviceRegistration(
            revision: 9, appVersion: "1", bundleId: "b", name: nil, apple: token.map { AppleRegistration(token: $0, environment: "production") },
            permissions: Permissions(alerts: alerts, timeSensitive: true), sealing: SealingRegistration(key: "k", keyId: "k1"),
            ntfyOrigin: "https://n", topics: topics, rules: rules)
    }

    @Test func fingerprintIgnoresTheRevisionOnly() {
        let base = RegistrationPlan.fingerprint(Self.registration())
        var other = Self.registration()
        other.revision = 1
        #expect(RegistrationPlan.fingerprint(other) == base)
        #expect(RegistrationPlan.fingerprint(Self.registration(token: "t2")) != base)
        #expect(RegistrationPlan.fingerprint(Self.registration(alerts: false)) != base)
        #expect(RegistrationPlan.fingerprint(Self.registration(topics: ["a", "b"])) != base)
        var muted = RuleTable.standard
        muted.topics["a"] = TopicRules(muteUntil: 5)
        #expect(RegistrationPlan.fingerprint(Self.registration(rules: muted)) != base)
    }

    @Test func decisions() {
        let fp = "x"
        let fresh = RegistrationState(revision: 3, fingerprint: fp, registeredAt: 1000)
        #expect(RegistrationPlan.decide(state: fresh, fingerprint: fp, now: 2000, home: true, force: false) == .upToDate)
        #expect(RegistrationPlan.decide(state: fresh, fingerprint: fp, now: 2000, home: true, force: true) == .send)
        #expect(RegistrationPlan.decide(state: fresh, fingerprint: "y", now: 2000, home: true, force: false) == .send)
        #expect(RegistrationPlan.decide(state: fresh, fingerprint: "y", now: 2000, home: false, force: false) == .queue)
        #expect(RegistrationPlan.decide(state: fresh, fingerprint: fp, now: 1000 + 12 * 3600 + 1, home: true, force: false) == .send)
        #expect(RegistrationPlan.decide(state: RegistrationState(), fingerprint: fp, now: 5, home: true, force: false) == .send)
        #expect(RegistrationPlan.isPending(state: fresh, fingerprint: "y") && !RegistrationPlan.isPending(state: fresh, fingerprint: fp))
    }

    @Test func rulesTableFromChannels() {
        let defaults = RuleTable.builtIn
        let table = RulesBuilder.table(defaults: defaults, channels: [
            ChannelRuleInput(topic: "muted", muteUntil: 500),
            ChannelRuleInput(topic: "ended", muteUntil: 50),
            ChannelRuleInput(topic: "plain"),
            ChannelRuleInput(topic: "lowered", overrides: [4: RuleEntry(level: .active, sound: nil), 9: RuleEntry(level: .none, sound: nil)]),
        ], now: 100)
        #expect(Set(table.topics.keys) == ["muted", "lowered"])
        #expect(table.topics["muted"]?.muteUntil == 500)
        #expect(table.topics["lowered"]?.priorities?.keys.sorted() == ["4"])
        #expect(table.defaults == defaults)
    }

    @Test func extensionOnlyLowersWhatTheTableSays() {
        let table = RulesBuilder.table(defaults: RuleTable.builtIn, channels: [
            ChannelRuleInput(topic: "m", muteUntil: 500), ChannelRuleInput(topic: "l", overrides: [5: RuleEntry(level: .active, sound: "default")]),
        ], now: 100)
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "m", priority: 4, rules: table, now: 100) == LocalAdjustment(level: .passive, silent: true))
        #expect(LocalPolicy.adjust(pushed: .timeSensitive, topic: "l", priority: 5, rules: table, now: 100).level == .active)
        // The table never raises: priority 2 stays passive even if the table said critical elsewhere.
        #expect(LocalPolicy.adjust(pushed: .passive, topic: "l", priority: 2, rules: table, now: 100).level == .passive)
    }
}
