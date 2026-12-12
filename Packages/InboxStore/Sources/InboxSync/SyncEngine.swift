import Foundation
import InboxCore
import InboxStore

public struct SyncOptions: Sendable {
    public var ntfyOrigin: String
    /// How long events wait to be written together.
    public var flushInterval: Duration = .milliseconds(100)
    public var maxBatch = 200
    /// Waits between attempts, growing; the last repeats.
    public var backoff: [Duration] = [.seconds(1), .seconds(2), .seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    /// How often the loop looks again while there is nothing to follow.
    public var idleWait: Duration = .seconds(30)
    public var journalPage = 200

    public init(ntfyOrigin: String) { self.ntfyOrigin = ntfyOrigin }
}

/// Keeps the database complete (PLAN 5.4): reads the extension's files, the relay's journal and ntfy's replay, then follows
/// one live stream. Push is only the first source; everything is deduplicated by event id in the store.
public actor SyncEngine {
    private let store: InboxStore
    private let relay: (any RelayAPI)?
    private let ntfy: any NtfyAPI
    private let folder: any EventFolder
    private let keys: any SealKeys
    private let options: SyncOptions
    private let clock: @Sendable () -> Int
    private let rules: @Sendable () -> RuleTable?

    private let onState: @Sendable (LinkState) -> Void
    private let onApplied: @Sendable (ApplyResult) -> Void
    /// Called once per pass while at home (registration, files waiting for home).
    private let onHome: @Sendable () async -> Void

    public private(set) var state: LinkState = .stopped
    private var loop: Task<Void, Never>?
    private var connection: Task<Void, Error>?
    private var sleeper: Task<Void, Never>?
    private var nudged = false
    private var buffer: [InboxEvent] = []
    private var flushTask: Task<Void, Never>?
    private var firstSeenOnStream: Set<String> = []

    public init(
        store: InboxStore, relay: (any RelayAPI)?, ntfy: any NtfyAPI, folder: any EventFolder, keys: any SealKeys,
        options: SyncOptions, clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) },
        rules: @escaping @Sendable () -> RuleTable? = { nil },
        onState: @escaping @Sendable (LinkState) -> Void = { _ in },
        onApplied: @escaping @Sendable (ApplyResult) -> Void = { _ in },
        onHome: @escaping @Sendable () async -> Void = {}
    ) {
        self.store = store; self.relay = relay; self.ntfy = ntfy; self.folder = folder; self.keys = keys
        self.options = options; self.clock = clock; self.rules = rules
        self.onState = onState; self.onApplied = onApplied; self.onHome = onHome
    }

    // MARK: control

    public func start() {
        guard loop == nil else { return }
        loop = Task { await self.run() }
    }

    public func stop() async {
        let l = loop
        loop = nil
        l?.cancel()
        connection?.cancel()
        sleeper?.cancel()
        await l?.value
        await flushBuffer()
        setState(.stopped)
    }

    /// The network changed or the app came forward: look again now instead of waiting out the backoff.
    public func nudge() {
        nudged = true
        sleeper?.cancel()
    }

    /// Foreground or a silent push: read the extension's files and the journal now, without dropping the live stream.
    public func refresh() async {
        nudge()
        await importFolder()
        if let relay, await relay.probe() {
            await onHome()
            await catchUpJournal(relay)
            await flushReceipts(relay)
        }
    }

    /// The followed topics changed: reconnect so the new set is read (a new topic first replays its history).
    public func topicsChanged() {
        nudged = true
        connection?.cancel()
        sleeper?.cancel()
    }

    private func setState(_ s: LinkState) {
        guard s != state else { return }
        state = s
        onState(s)
    }

    private func pause(_ d: Duration) async {
        if nudged { nudged = false; return }
        let t = Task { _ = try? await Task.sleep(for: d) }
        sleeper = t
        await t.value
        sleeper = nil
        nudged = false
    }

    // MARK: loop

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            await importFolder()
            if let relay {
                if await relay.probe() {
                    await onHome()
                    await catchUpJournal(relay)
                    await flushReceipts(relay)
                } else {
                    setState(.away)
                    await pause(options.backoff[min(failures, options.backoff.count - 1)])
                    failures += 1
                    continue
                }
            }
            let topics = (try? store.subscribedTopics()) ?? []
            if topics.isEmpty {
                setState(.connecting)
                await pause(options.idleWait)
                continue
            }
            setState(.connecting)
            let opened = OpenFlag()
            let task = Task { try await self.follow(topics: topics, opened: opened) }
            connection = task
            let result = await task.result
            connection = nil
            await flushBuffer()
            if Task.isCancelled { break }
            if case .failure(let error) = result, error is CancellationError { failures = 0; continue }
            failures = opened.value ? 0 : failures + 1
            if relay != nil, let r = relay, await !r.probe() { setState(.away) } else { setState(.connecting) }
            await pause(options.backoff[min(failures, options.backoff.count - 1)])
        }
    }

    final class OpenFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var open = false
        var value: Bool { lock.lock(); defer { lock.unlock() }; return open }
        func set() { lock.lock(); open = true; lock.unlock() }
    }

    // MARK: sources

    /// Events the extension wrote while the app was closed, and its receipts.
    public func importFolder() async {
        let events = folder.readEvents()
        if !events.items.isEmpty {
            if (try? await ingest(events.items.map(InboxEvent.init(file:)))) != nil { folder.discardEvents(events.handles) }
        }
        let receipts = folder.readReceipts()
        if !receipts.items.isEmpty {
            var ok = true
            for r in receipts.items {
                guard let text = Self.json(r), (try? store.enqueue(kind: "receipt", payload: text)) != nil else { ok = false; break }
            }
            if ok { folder.discardReceipts(receipts.handles) }
        }
    }

    private static func json<T: Encodable>(_ v: T) -> String? {
        (try? JSONEncoder().encode(v)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Reads the journal after the last contiguous number, in pages (step 3).
    func catchUpJournal(_ relay: any RelayAPI) async {
        guard let deviceId = keys.deviceId() else { return }
        for _ in 0..<50 {
            guard let ledger = try? store.ledger() else { return }
            guard let reply = try? await relay.journal(after: ledger.contiguous, limit: options.journalPage) else { return }
            try? store.recordGateway(origin: "relay", highSeq: reply.highSeq, oldestSeq: reply.oldestSeq, now: clock())
            let now = clock()
            var events: [InboxEvent] = []
            var unreadable: [Int] = []
            for entry in reply.entries {
                guard let key = keys.key(forId: entry.k),
                      let sealed = try? SealedPush.open(entry.envelope, key: key, deviceId: deviceId)
                else { unreadable.append(entry.s); continue }
                let nid = Identifiers.notificationId(deviceId: deviceId, origin: options.ntfyOrigin, topic: sealed.t, logicalId: sealed.l)
                events.append(InboxEvent(sealed: sealed, seq: entry.s, notificationId: nid, via: .journal, receivedAt: now))
            }
            if JournalPlan.historyLost(after: ledger.contiguous, oldestSeq: reply.oldestSeq), let oldest = reply.oldestSeq {
                let before = events.map(\.time).min() ?? (now - StreamPlan.recoveryWindow)
                try? store.skipSeq(to: oldest - 1, incompleteBefore: before)
            }
            try? store.recordSeqs(unreadable)
            _ = try? await ingest(events)
            if !reply.more || reply.entries.isEmpty { return }
        }
    }

    /// Step 4: new topics are read in full once, then one stream follows all of them.
    func follow(topics: [String], opened: OpenFlag) async throws {
        let cursors = try store.cursors()
        let now = clock()
        let plan = StreamPlan.plan(topics: topics, cursors: cursors, now: now)
        if !plan.outOfWindow.isEmpty { try store.markIncomplete(topics: plan.outOfWindow, before: plan.windowStart) }
        if !plan.newTopics.isEmpty {
            let replay = try await ntfy.poll(topics: plan.newTopics, since: "all")
            try await ingest(events(from: replay.events, via: .poll))
            if replay.truncated { try markTruncated(replay.events, topics: plan.newTopics) }
        }
        firstSeenOnStream = []
        let started = clock()
        let live = try await ntfy.stream(topics: topics, since: plan.since)
        opened.set()
        setState(.live)
        do {
            for try await e in live.events {
                try Task.checkCancellation()
                if live.truncated, e.time <= started, !firstSeenOnStream.contains(e.topic), e.kind != .keepalive, e.kind != .open {
                    firstSeenOnStream.insert(e.topic)
                    try store.markIncomplete(topics: [e.topic], before: e.time)
                }
                if let event = InboxEvent(ntfy: e, origin: options.ntfyOrigin, deviceId: keys.deviceId() ?? "", via: .stream, receivedAt: clock(), rules: rules()) {
                    await enqueue(event)
                }
            }
        } catch {
            await flushBuffer()
            throw error
        }
        await flushBuffer()
    }

    private func markTruncated(_ replay: [NtfyEvent], topics: [String]) throws {
        for topic in topics {
            if let first = replay.filter({ $0.topic == topic }).map(\.time).min() {
                try store.markIncomplete(topics: [topic], before: first)
            }
        }
    }

    private func events(from ntfyEvents: [NtfyEvent], via: EventVia) -> [InboxEvent] {
        let device = keys.deviceId() ?? ""
        let now = clock()
        let table = rules()
        return ntfyEvents.compactMap {
            InboxEvent(ntfy: $0, origin: options.ntfyOrigin, deviceId: device, via: via, receivedAt: now, rules: table)
        }
    }

    // MARK: writing

    private func enqueue(_ e: InboxEvent) async {
        buffer.append(e)
        if buffer.count >= options.maxBatch {
            await flushBuffer()
        } else if flushTask == nil {
            let interval = options.flushInterval
            flushTask = Task { [weak self] in
                _ = try? await Task.sleep(for: interval)
                await self?.flushBuffer()
            }
        }
    }

    private func flushBuffer() async {
        flushTask = nil
        guard !buffer.isEmpty else { return }
        let batch = buffer
        buffer = []
        _ = try? await ingest(batch)
    }

    /// Applies events in one transaction and tells the app. Newly received journal entries are queued as receipts.
    @discardableResult
    func ingest(_ events: [InboxEvent]) async throws -> ApplyResult {
        guard !events.isEmpty else { return ApplyResult() }
        let result = try store.apply(events, origin: options.ntfyOrigin, now: clock(), historyIsRead: true)
        for o in result.outcomes where o.via == .journal {
            guard let s = o.seq, o.action != .ignore(.duplicate) else { continue }
            if let text = Self.json(ReceiptFile(s: s, e: o.eventId, at: clock(), via: "journal")) {
                _ = try? store.enqueue(kind: "receipt", payload: text)
            }
        }
        onApplied(result)
        return result
    }

    /// Tells the relay what the phone holds: the contiguous number, and what arrived by which route.
    public func flushReceipts() async {
        if let relay { await flushReceipts(relay) }
    }

    func flushReceipts(_ relay: any RelayAPI) async {
        for _ in 0..<5 {
            guard let items = try? store.outbox(kind: "receipt", limit: 200), let ledger = try? store.ledger() else { return }
            let sent = (try? store.kv("receipt.sent")).flatMap { $0 }.flatMap(Int.init) ?? -1
            if items.isEmpty && ledger.contiguous == sent { return }
            let files = items.compactMap { $0.payload.data(using: .utf8).flatMap { try? JSONDecoder().decode(ReceiptFile.self, from: $0) } }
            do {
                try await relay.receipts(ReceiptsRequest(contiguous: ledger.contiguous, items: files))
            } catch {
                try? store.failOutbox(ids: items.map(\.id), error: "\(error)")
                return
            }
            try? store.removeOutbox(ids: items.map(\.id))
            try? store.setKV("receipt.sent", String(ledger.contiguous))
            if items.count < 200 { return }
        }
    }
}
