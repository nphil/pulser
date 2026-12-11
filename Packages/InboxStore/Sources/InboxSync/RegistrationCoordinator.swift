import Foundation
import InboxCore
import InboxStore

/// Device facts that go into a registration; the channel list and rules come from the database.
public struct RegistrationDevice: Sendable, Equatable {
    public var appVersion: String
    public var bundleId: String
    public var name: String?
    /// nil until the phone has a push token.
    public var apple: AppleRegistration?
    public var permissions: Permissions
    public var sealing: SealingRegistration
    public var ntfyOrigin: String
    /// Phone-wide default rules (the built-in table).
    public var defaults: [String: RuleEntry]

    public init(
        appVersion: String, bundleId: String, name: String?, apple: AppleRegistration?, permissions: Permissions,
        sealing: SealingRegistration, ntfyOrigin: String, defaults: [String: RuleEntry] = RuleTable.standard.defaults
    ) {
        self.appVersion = appVersion; self.bundleId = bundleId; self.name = name; self.apple = apple
        self.permissions = permissions; self.sealing = sealing; self.ntfyOrigin = ntfyOrigin; self.defaults = defaults
    }
}

public enum RegistrationOutcome: Sendable, Equatable {
    /// No relay or no device facts yet.
    case notConfigured
    case upToDate
    /// A change is waiting for the relay to be reachable (shown as "waiting for home").
    case queued
    case registered(accepted: [String], rejected: [RejectedTopic])
    /// The relay refused (status/code); not retried until something changes or the next refresh.
    case failed(String)
    /// Another reconcile was running; it will run once more.
    case merged
}

/// Sends the registration to the relay whenever it changed (PLAN 5.5): a push token, permission, key, topic, mute or rule.
/// Serialised: a change during a send makes one more pass after it. Changes made while the relay is unreachable are kept
/// (the stored fingerprint stays old) and go out at the next pass at home.
public actor RegistrationCoordinator {
    static let stateKey = "registration.state"

    private let store: InboxStore
    private let relay: (any RelayAPI)?
    private let device: @Sendable () async -> RegistrationDevice?
    private let clock: @Sendable () -> Int
    private var running = false
    private var again = false
    private var againForce = false
    public private(set) var last: RegistrationOutcome = .notConfigured

    public init(
        store: InboxStore, relay: (any RelayAPI)?, device: @escaping @Sendable () async -> RegistrationDevice?,
        clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) }
    ) {
        self.store = store; self.relay = relay; self.device = device; self.clock = clock
    }

    public func state() throws -> RegistrationState {
        try store.kvValue(Self.stateKey, as: RegistrationState.self) ?? RegistrationState()
    }

    func build(_ d: RegistrationDevice, revision: Int) throws -> DeviceRegistration {
        let now = clock()
        let channels = try store.channels().filter(\.subscribed)
        let rules = RulesBuilder.table(defaults: d.defaults, channels: channels.map(\.ruleInput), now: now)
        return DeviceRegistration(
            revision: revision, appVersion: d.appVersion, bundleId: d.bundleId, name: d.name, apple: d.apple,
            permissions: d.permissions, sealing: d.sealing, ntfyOrigin: d.ntfyOrigin,
            topics: try store.subscribedTopics(), rules: rules)
    }

    /// The table the extension reads (`Snapshot/channels.json`): the same one the relay gets.
    public func currentRules(defaults: [String: RuleEntry]) throws -> RuleTable {
        RulesBuilder.table(defaults: defaults, channels: try store.channels().filter(\.subscribed).map(\.ruleInput), now: clock())
    }

    /// Whether the relay has not yet got the latest settings.
    public func isPending() async -> Bool {
        guard relay != nil, let d = await device(), let reg = try? build(d, revision: 0), let st = try? state() else { return false }
        return RegistrationPlan.isPending(state: st, fingerprint: RegistrationPlan.fingerprint(reg))
    }

    @discardableResult
    public func reconcile(force: Bool = false) async -> RegistrationOutcome {
        if running { again = true; againForce = againForce || force; return .merged }
        running = true
        var outcome = await pass(force: force)
        while again {
            let f = againForce
            again = false; againForce = false
            outcome = await pass(force: f)
        }
        running = false
        last = outcome
        return outcome
    }

    private func pass(force: Bool) async -> RegistrationOutcome {
        guard let relay, let d = await device() else { return .notConfigured }
        do {
            var st = try state()
            for _ in 0..<3 {
                let fingerprint = RegistrationPlan.fingerprint(try build(d, revision: 0))
                let home = await relay.probe()
                switch RegistrationPlan.decide(state: st, fingerprint: fingerprint, now: clock(), home: home, force: force) {
                case .upToDate: return .upToDate
                case .queue: return .queued
                case .send: break
                }
                let reply: RegistrationReply
                do {
                    reply = try await relay.register(try build(d, revision: st.revision + 1))
                } catch RelayFailure.unreachable {
                    return .queued
                } catch let RelayFailure.status(code, detail) {
                    return .failed(detail ?? "status \(code)")
                } catch {
                    return .failed("\(error)")
                }
                if reply.applied {
                    st = RegistrationState(revision: reply.revision, fingerprint: fingerprint, registeredAt: clock())
                    try store.setKVValue(Self.stateKey, st)
                    if let high = reply.highSeq {
                        try? store.recordGateway(origin: "relay", highSeq: high, oldestSeq: nil, now: clock())
                        // A fresh relay record counts from 1 again: our higher number would hide its new entries.
                        if let held = try? store.ledger(), held.contiguous > high { try? store.resetSeq(to: high) }
                    }
                    return .registered(accepted: reply.accepted, rejected: reply.rejected)
                }
                // The relay holds a higher revision (a reinstall lost ours): continue above it.
                st.revision = max(st.revision, reply.revision)
                try store.setKVValue(Self.stateKey, st)
            }
            return .failed("revision")
        } catch {
            return .failed("\(error)")
        }
    }
}
