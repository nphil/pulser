import Foundation
import InboxCore
import InboxStore
@testable import InboxSync

let ntfyOrigin = "https://ntfy.example.net"
let deviceId = "dev1"
let sealKey = Data(repeating: 7, count: 32)
let now = 2_000_000

/// Threads are involved, so shared state sits behind a lock.
final class Locked<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ v: T) { value = v }
    func with<R>(_ f: (inout T) throws -> R) rethrows -> R { lock.lock(); defer { lock.unlock() }; return try f(&value) }
    var get: T { with { $0 } }
}

func nev(_ id: String, _ topic: String, _ time: Int, seqId: String? = nil, title: String? = nil, event: String = "message", attachment: NtfyAttachment? = nil) -> NtfyEvent {
    var o: [String: Any] = ["id": id, "time": time, "event": event, "topic": topic, "message": "m-\(id)"]
    if let seqId { o["sequence_id"] = seqId }
    if let title { o["title"] = title }
    if let attachment, let d = try? JSONEncoder().encode(attachment), let j = try? JSONSerialization.jsonObject(with: d) { o["attachment"] = j }
    return NtfyEvent.parse(line: try! JSONSerialization.data(withJSONObject: o))!
}

func sealedEntry(seq: Int, id: String, topic: String, time: Int, logical: String? = nil, ev: String? = nil, keyId: String = "k1", key: Data = sealKey) -> JournalEntry {
    let event = SealedEvent(e: id, t: topic, l: logical ?? id, ts: time, ti: "j-\(id)", m: "body", p: 3, lv: .active, ev: ev)
    let (n, c) = try! SealedPush.seal(plaintext: Data(event.plaintextJSON().utf8), key: key, nonce: Data(repeating: UInt8(seq), count: 12), deviceId: deviceId, seq: seq, keyId: keyId)
    let json = #"{"s":\#(seq),"e":"\#(id)","d":"push","st":"sent","k":"\#(keyId)","v":1,"n":"\#(n)","c":"\#(c)"}"#
    return try! JSONDecoder().decode(JournalEntry.self, from: Data(json.utf8))
}

func regReply(applied: Bool, revision: Int, accepted: [String], highSeq: Int?) -> RegistrationReply {
    var o: [String: Any] = ["applied": applied, "revision": revision, "accepted": accepted, "rejected": []]
    if let highSeq { o["highSeq"] = highSeq }
    return try! JSONDecoder().decode(RegistrationReply.self, from: JSONSerialization.data(withJSONObject: o))
}

func journalReply(entries: [JournalEntry], highSeq: Int, oldestSeq: Int?, more: Bool) -> JournalReply {
    var o: [String: Any] = ["entries": try! JSONSerialization.jsonObject(with: JSONEncoder().encode(entries)), "highSeq": highSeq, "more": more]
    if let oldestSeq { o["oldestSeq"] = oldestSeq }
    return try! JSONDecoder().decode(JournalReply.self, from: JSONSerialization.data(withJSONObject: o))
}

final class FakeRelay: RelayAPI {
    struct S {
        var reachable = true
        var entries: [JournalEntry] = []
        var oldestSeq: Int? = nil
        var storedRevision = 0
        var registrations: [DeviceRegistration] = []
        var receiptCalls: [ReceiptsRequest] = []
        var journalAfters: [Int] = []
        var registerStatus: Int?
        var rejectApplyCount = 0
    }
    let s = Locked(S())
    var reachable: Bool { get { s.get.reachable } set { s.with { $0.reachable = newValue } } }

    func probe() async -> Bool { s.get.reachable }

    func register(_ r: DeviceRegistration) async throws -> RegistrationReply {
        try s.with { st in
            guard st.reachable else { throw RelayFailure.unreachable }
            if let code = st.registerStatus { throw RelayFailure.status(code, code: "bad") }
            st.registrations.append(r)
            if r.revision <= st.storedRevision {
                return regReply(applied: false, revision: st.storedRevision, accepted: [], highSeq: nil)
            }
            st.storedRevision = r.revision
            return regReply(applied: true, revision: r.revision, accepted: r.topics, highSeq: st.entries.last?.s)
        }
    }

    func journal(after: Int, limit: Int) async throws -> JournalReply {
        try s.with { st in
            guard st.reachable else { throw RelayFailure.unreachable }
            st.journalAfters.append(after)
            let all = st.entries.filter { $0.s > after }.sorted { $0.s < $1.s }
            let page = Array(all.prefix(limit))
            return journalReply(entries: page, highSeq: st.entries.last?.s ?? 0, oldestSeq: st.oldestSeq ?? st.entries.first?.s, more: all.count > page.count)
        }
    }

    func receipts(_ request: ReceiptsRequest) async throws {
        try s.with { st in
            guard st.reachable else { throw RelayFailure.unreachable }
            st.receiptCalls.append(request)
        }
    }
}

final class FakeNtfy: NtfyAPI {
    struct S {
        var reachable = true
        var history: [NtfyEvent] = []
        var truncated = false
        var polls: [(topics: [String], since: String)] = []
        var streams: [(topics: [String], since: Int)] = []
        var conts: [AsyncThrowingStream<NtfyEvent, Error>.Continuation] = []
    }
    let s = Locked(S())

    func poll(topics: [String], since: String) async throws -> NtfyReplay {
        try s.with { st in
            guard st.reachable else { throw RelayFailure.unreachable }
            st.polls.append((topics, since))
            let t = since == "all" ? 0 : (Int(since) ?? 0)
            return NtfyReplay(events: st.history.filter { topics.contains($0.topic) && $0.time >= t }, truncated: st.truncated)
        }
    }

    func stream(topics: [String], since: Int) async throws -> NtfyLiveStream {
        try s.with { st in
            guard st.reachable else { throw RelayFailure.unreachable }
            st.streams.append((topics, since))
            let replay = st.history.filter { topics.contains($0.topic) && $0.time >= since }
            let (stream, cont) = AsyncThrowingStream<NtfyEvent, Error>.makeStream()
            replay.forEach { cont.yield($0) }
            st.conts.append(cont)
            return NtfyLiveStream(truncated: st.truncated, events: stream)
        }
    }

    /// A live event on the open connection (and kept as history).
    func publish(_ e: NtfyEvent, live: Bool = true) {
        s.with { st in
            st.history.append(e)
            if live { st.conts.last?.yield(e) }
        }
    }

    func dropConnection() { s.with { st in st.conts.last?.finish(throwing: RelayFailure.unreachable); st.conts.removeAll() } }
}

final class FakeFolder: EventFolder {
    let events = Locked<[(String, EventFile)]>([])
    let receipts = Locked<[(String, ReceiptFile)]>([])
    let discarded = Locked<[String]>([])
    func readEvents() -> FolderBatch<EventFile> { let e = events.get; return FolderBatch(items: e.map(\.1), handles: e.map(\.0)) }
    func discardEvents(_ handles: [String]) { events.with { $0.removeAll { handles.contains($0.0) } }; discarded.with { $0 += handles } }
    func readReceipts() -> FolderBatch<ReceiptFile> { let e = receipts.get; return FolderBatch(items: e.map(\.1), handles: e.map(\.0)) }
    func discardReceipts(_ handles: [String]) { receipts.with { $0.removeAll { handles.contains($0.0) } } }
}

struct FakeKeys: SealKeys {
    func deviceId() -> String? { "dev1" }
    func key(forId keyId: String) -> Data? { keyId == "k1" ? sealKey : nil }
}

final class FakeDownloader: FileDownloader {
    let started = Locked<[DownloadRequest]>([])
    let cancelled = Locked<[Int64]>([])
    func start(_ request: DownloadRequest) { started.with { $0.append(request) } }
    func cancel(messageId: Int64) { cancelled.with { $0.append(messageId) } }
}

func waitUntil(_ what: String = "", timeout: Double = 5, _ cond: () async throws -> Bool) async throws {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if try await cond() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw WaitTimeout(what: what)
}

struct WaitTimeout: Error, CustomStringConvertible { var what: String; var description: String { "timed out: \(what)" } }

struct Rig {
    let store: InboxStore
    let relay = FakeRelay()
    let ntfy = FakeNtfy()
    let folder = FakeFolder()
    let engine: SyncEngine
    let states = Locked<[LinkState]>([])
    let applied = Locked<[ApplyResult]>([])
    let homes = Locked<Int>(0)

    init(store: InboxStore? = nil, relayConfigured: Bool = true) throws {
        let st = try store ?? InboxStore.inMemory()
        self.store = st
        var o = SyncOptions(ntfyOrigin: ntfyOrigin)
        o.flushInterval = .milliseconds(5)
        o.backoff = [.milliseconds(10), .milliseconds(20)]
        o.idleWait = .milliseconds(30)
        let relay = self.relay, states = self.states, applied = self.applied, homes = self.homes
        engine = SyncEngine(
            store: st, relay: relayConfigured ? relay : nil, ntfy: ntfy, folder: folder, keys: FakeKeys(), options: o,
            clock: { now }, onState: { s in states.with { $0.append(s) } }, onApplied: { r in applied.with { $0.append(r) } },
            onHome: { homes.with { $0 += 1 } })
    }

    func titles() throws -> [String?] { try store.inboxPage(limit: 500).rows.map(\.title) }
    func ids() throws -> Set<String> { Set(try store.inboxPage(limit: 500).rows.map(\.eventId)) }
}
