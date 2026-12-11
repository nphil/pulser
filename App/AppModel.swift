import CryptoKit
import Foundation
import InboxCore
import Network
import Observation
import UIKit
@preconcurrency import UserNotifications

/// The app's state and the effects around it. Decisions live in `InboxCore`; this performs them.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    enum Reach { case unknown, home, away }

    private(set) var settings: AppSettings
    private(set) var items: [InboxItem] = []
    private(set) var reach: Reach = .unknown
    private(set) var ntfyReachable: Bool?
    private(set) var appleToken = ""
    private(set) var registrationNote = "Not registered yet."
    private(set) var registrationPending = false
    private(set) var testNote = ""
    private(set) var isSendingTest = false
    private(set) var isConnecting = false
    private(set) var lastImportError: String?
    var setupError: String?

    @ObservationIgnored private var inbox: InboxItems
    @ObservationIgnored private let store: any InboxStoring
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var isImporting = false
    @ObservationIgnored private var isRegistering = false
    @ObservationIgnored private var registrationRerun = false

    private init() {
        if AppEnvironment.isFake { AppEnvironment.prepareFake() }
        let store = JSONInboxStore()
        self.store = store
        settings = SettingsStore.load()
        inbox = store.load()
        items = inbox.items
    }

    var isPaired: Bool { settings.paired }

    /// The one calm line of PLAN section 3.
    var statusLine: String {
        switch reach {
        case .unknown: "Checking the relay…"
        case .home: "Connected to home."
        case .away: "Away from home. History catches up on home Wi-Fi or Tailscale."
        }
    }

    // MARK: launch and foreground (PLAN 5.4 steps 1 to 3)

    func start() async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        await importEvents()
        guard settings.paired else { return }
        startMonitoring()
        if !AppEnvironment.isFake { UIApplication.shared.registerForRemoteNotifications() }
        writeSnapshot()
        await probeRelay()
        guard reach == .home else { return }
        await registerIfNeeded()
        await flushReceipts()
    }

    private func startMonitoring() {
        guard monitor == nil, !AppEnvironment.isFake else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in
            Task { @MainActor in await AppModel.shared.networkChanged() }
        }
        monitor.start(queue: DispatchQueue(label: "net.path", qos: .utility))
        self.monitor = monitor
    }

    private func networkChanged() async {
        try? await Task.sleep(for: .seconds(1))
        await probeRelay()
        guard reach == .home else { return }
        await registerIfNeeded()
        await flushReceipts()
    }

    func probeRelay() async {
        guard let client = makeClient() else {
            reach = .unknown
            return
        }
        reach = await client.probe() ? .home : .away
        if reach == .home, let origin = settings.ntfyOrigin {
            ntfyReachable = await NtfyClient.healthy(origin: origin, token: Secrets.store.get(Secrets.ntfyToken))
        } else {
            ntfyReachable = nil
        }
    }

    // MARK: first run

    func connect(ntfyURL: String, ntfyToken: String, relayURL: String, code: String, topicsText: String) async {
        setupError = nil
        guard let ntfyOrigin = Identifiers.origin(of: ntfyURL) else {
            setupError = "The ntfy address must start with https:// or http://."
            return
        }
        guard let relayOrigin = Identifiers.origin(of: relayURL) else {
            setupError = "The relay address must start with https:// or http://."
            return
        }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            setupError = "Enter the pairing code shown in the relay page."
            return
        }
        isConnecting = true
        defer { isConnecting = false }
        guard let deviceId = ensureDeviceId(), ensureSealingKey() != nil else {
            setupError = "The keychain would not save this phone's identity, so nothing was set up. Restart the phone and try again."
            return
        }
        var next = settings
        next.ntfyURL = ntfyOrigin
        next.relayURL = relayOrigin
        next.topics = Topics.parse(topicsText)
        next.deviceName = UIDevice.current.name
        do {
            let client = GatewayClient(origin: relayOrigin, deviceId: deviceId, token: nil)
            let reply = try await client.pair(code: code, deviceName: next.deviceName)
            guard Secrets.store.set(reply.token, for: Secrets.relayToken) else {
                setupError = "The relay accepted the code, but the keychain would not save the access it gave. Make a new pairing code and try again."
                return
            }
        } catch GatewayClient.Failure.unreachable {
            setupError = "The relay cannot be reached. Join the home Wi-Fi or turn Tailscale on, then try again."
            return
        } catch GatewayClient.Failure.status(let status, let detail) {
            setupError = status == 403 && detail?.code == "pairing_invalid"
                ? "That code is not valid, was used already, or has expired."
                : "The relay refused the pairing (\(detail?.code ?? "HTTP \(status)"))."
            return
        } catch {
            setupError = "The relay gave an answer this app does not understand."
            return
        }
        if !ntfyToken.isEmpty, !Secrets.store.set(ntfyToken, for: Secrets.ntfyToken) {
            Secrets.store.remove(Secrets.relayToken)
            setupError = "The keychain would not save the ntfy token. Make a new pairing code and try again."
            return
        }
        next.paired = true
        settings = next
        SettingsStore.save(settings)
        writeSnapshot()
        await requestPermission()
        await start()
    }

    private func requestPermission() async {
        guard !AppEnvironment.isFake else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        UIApplication.shared.registerForRemoteNotifications()
    }

    // MARK: registration (PLAN 7, reliability 4)

    func appleTokenReceived(_ hex: String) {
        guard hex != appleToken else { return }
        appleToken = hex
        Task {
            if reach == .unknown { await probeRelay() }
            await registerIfNeeded()
        }
    }

    func setTopics(_ topics: [String]) {
        settings.topics = Array(topics.prefix(Topics.maximum))
        SettingsStore.save(settings)
        writeSnapshot()
        Task {
            if reach == .unknown { await probeRelay() }
            await registerIfNeeded()
        }
    }

    /// Sends the registration when something changed or 12 hours passed; queued (and shown as waiting) while away.
    /// One send at a time: a call that arrives while one is running asks for another pass afterwards, which builds its body
    /// again from the state at that moment, so an older body can never be sent after a newer one.
    func registerIfNeeded(force: Bool = false) async {
        if isRegistering {
            registrationRerun = true
            return
        }
        isRegistering = true
        defer { isRegistering = false }
        var force = force
        repeat {
            registrationRerun = false
            await registerOnce(force: force)
            force = false
        } while registrationRerun
    }

    private func registerOnce(force: Bool) async {
        guard settings.paired, let client = makeClient(), let ntfyOrigin = settings.ntfyOrigin else { return }
        for attempt in 0..<2 {
            // Rebuilt from the current state before every send, the retry included.
            guard let keyId = Secrets.store.get(Secrets.currentKeyId), let key = Secrets.store.get(Secrets.sealKey(keyId)) else {
                registrationNote = "The sealing key is missing from the keychain."
                return
            }
            let permissions = await currentPermissions()
            var registration = DeviceRegistration(
                revision: 0, appVersion: AppEnvironment.appVersion, bundleId: Bundle.main.bundleIdentifier ?? "",
                name: settings.deviceName.isEmpty ? nil : settings.deviceName,
                apple: appleToken.isEmpty ? nil : AppleRegistration(token: appleToken, environment: Self.apsEnvironment()),
                permissions: permissions, sealing: SealingRegistration(key: key, keyId: keyId),
                ntfyOrigin: ntfyOrigin, topics: settings.topics, rules: settings.rules)
            let fingerprint = Self.fingerprint(registration)
            let now = Int(Date().timeIntervalSince1970)
            let changed = fingerprint != settings.registeredFingerprint
            if attempt == 0 {
                guard changed || force || now - (settings.registeredAt ?? 0) > 12 * 3600 else {
                    registrationPending = false
                    return
                }
                registrationPending = changed
                guard reach == .home else {
                    registrationNote = "Waiting for home: the registration is sent when the relay can be reached."
                    return
                }
            }
            settings.revision += 1
            SettingsStore.save(settings)
            registration.revision = settings.revision
            do {
                let reply = try await client.register(registration)
                if reply.applied {
                    settings.registeredFingerprint = fingerprint
                    settings.registeredAt = now
                    SettingsStore.save(settings)
                    registrationPending = false
                    let rejected = reply.rejected.isEmpty ? "" : " Refused: " + reply.rejected.map { "\($0.topic) (\($0.reason))" }.joined(separator: ", ") + "."
                    registrationNote = "Registered, revision \(reply.revision), \(reply.accepted.count) channels.\(rejected)"
                    return
                }
                // The relay holds a newer revision (for example after a reinstall): rise above it and send again.
                settings.revision = max(settings.revision, reply.revision)
            } catch GatewayClient.Failure.unreachable {
                reach = .away
                registrationNote = "Waiting for home: the relay did not answer."
                return
            } catch GatewayClient.Failure.status(let status, let detail) {
                registrationNote = "The relay refused the registration (\(detail?.reason ?? detail?.code ?? "HTTP \(status)"))."
                return
            } catch {
                registrationNote = "The relay's answer could not be read."
                return
            }
        }
        registrationNote = "The relay keeps a newer registration; trying again later."
    }

    private func currentPermissions() async -> Permissions {
        if AppEnvironment.isFake { return Permissions(alerts: true, timeSensitive: true) }
        let s = await UNUserNotificationCenter.current().notificationSettings()
        let allowed = [.authorized, .provisional, .ephemeral].contains(s.authorizationStatus)
        return Permissions(alerts: allowed && s.alertSetting != .disabled, timeSensitive: s.timeSensitiveSetting == .enabled)
    }

    /// The push environment of this build, from its embedded profile; TestFlight and App Store builds are production.
    static func apsEnvironment() -> String {
        ProbeModel.embeddedApsEnvironment() == "development" ? "development" : "production"
    }

    private static func fingerprint(_ registration: DeviceRegistration) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(registration)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: test, receipts

    func sendTest() async {
        guard let client = makeClient(), !isSendingTest else { return }
        isSendingTest = true
        defer { isSendingTest = false }
        testNote = "Sending…"
        do {
            let reply = try await client.test(TestRequest(level: "active", title: "Test", message: "Test from the app"))
            guard let seq = reply.seq else {
                testNote = "The relay did not say which message it sent."
                return
            }
            testNote = "Queued as number \(seq). Waiting for it to arrive…"
            for attempt in 0..<10 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
                await importEvents()
                if items.contains(where: { $0.seq == seq && $0.topic.hasSuffix("-test") }) {
                    testNote = "It arrived."
                    return
                }
            }
            testNote = "Sent. It has not arrived yet; check that notifications are on."
        } catch GatewayClient.Failure.unreachable {
            reach = .away
            testNote = "The relay cannot be reached from here."
        } catch GatewayClient.Failure.status(let status, let detail) {
            testNote = status == 429 ? "Too many tests. Wait a minute." : "The relay refused the test (\(detail?.code ?? "HTTP \(status)"))."
        } catch {
            testNote = "The relay's answer could not be read."
        }
    }

    /// Receipts the extension wrote, sent when home; each file is deleted once the relay accepted it.
    func flushReceipts() async {
        guard let client = makeClient() else { return }
        let names = SharedFiles.list("Receipts").filter { $0.hasSuffix(".json") }.prefix(500)
        var sent: [(String, ReceiptFile)] = []
        for name in names {
            if let data = SharedFiles.read(name, in: "Receipts"), let r = try? JSONDecoder().decode(ReceiptFile.self, from: data) {
                sent.append((name, r))
            } else {
                SharedFiles.remove(name, in: "Receipts")
            }
        }
        guard !sent.isEmpty else { return }
        do {
            try await client.receipts(ReceiptsRequest(contiguous: settings.contiguousSeq, items: sent.map { $0.1 }))
            for (name, _) in sent { SharedFiles.remove(name, in: "Receipts") }
        } catch {
            // Kept for the next time the relay can be reached.
        }
    }

    // MARK: events (PLAN 5.4 step 1)

    func importEvents() async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        let batch = await Task.detached(priority: .utility) { EventImporter.read() }.value
        let origin = settings.ntfyOrigin ?? ""
        let device = Secrets.store.get(Secrets.deviceId) ?? ""
        var changed = false
        for imported in batch.files.sorted(by: { $0.file.at < $1.file.at }) {
            var file = imported.file
            if !origin.isEmpty, !device.isEmpty {
                file.notificationId = Identifiers.notificationId(
                    deviceId: device, origin: origin, topic: file.event.t, logicalId: file.event.l)
            }
            if inbox.apply(file) { changed = true }
        }
        if changed {
            do {
                try store.save(inbox)
            } catch {
                lastImportError = "Could not save messages: \(error.localizedDescription)"
                return
            }
        }
        lastImportError = nil
        items = inbox.items
        EventImporter.discard(batch.files.map(\.name) + batch.unreadable + batch.probes.dropLast())
        if changed {
            writeSnapshot()
            updateBadge()
        }
    }

    func markRead(_ item: InboxItem) {
        inbox.markRead(id: item.id)
        try? store.save(inbox)
        items = inbox.items
        writeSnapshot()
        updateBadge()
    }

    private func writeSnapshot() {
        guard settings.paired else { return }
        SnapshotWriter.write(settings: settings, items: inbox)
    }

    private func updateBadge() {
        guard !AppEnvironment.isFake else { return }
        let count = inbox.unreadCount
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
    }

    // MARK: notification taps

    func handleResponse(action: String, eventId: String?) async {
        await importEvents()
        guard let eventId, let item = items.first(where: { $0.eventId == eventId }) else { return }
        markRead(item)
        let buttons = item.actions.enumerated().filter { $0.element.isSupported }.prefix(ActionCategory.maxButtons)
        guard let last = action.split(separator: ".").last, let index = Int(last), index < buttons.count else { return }
        let picked = Array(buttons)[index]
        let button = picked.element
        // Headers and bodies were kept out of the shared files; they are in the keychain.
        let secrets = Secrets.store.get(ActionSecret.account(eventId: eventId))
            .flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([ActionSecret].self, from: $0) }
        let secret = secrets.flatMap { picked.offset < $0.count ? $0[picked.offset] : nil }
        switch button.action {
        case "view":
            if let text = button.url, let url = URL(string: text) { _ = await UIApplication.shared.open(url) }
        case "copy":
            UIPasteboard.general.string = secret?.body ?? button.url ?? button.label
        default:
            break  // `http` buttons open the app on the list; running them is a later work package.
        }
    }

    // MARK: identity

    private func makeClient() -> GatewayClient? {
        guard let origin = settings.relayOrigin, let device = Secrets.store.get(Secrets.deviceId),
              let token = Secrets.store.get(Secrets.relayToken)
        else { return nil }
        return GatewayClient(origin: origin, deviceId: device, token: token)
    }

    private func ensureDeviceId() -> String? {
        if let existing = Secrets.store.get(Secrets.deviceId) { return existing }
        let id = UUID().uuidString
        return Secrets.store.set(id, for: Secrets.deviceId) ? id : nil
    }

    /// 32 random bytes made on the phone; the key never leaves except to the relay at registration.
    private func ensureSealingKey() -> String? {
        if let keyId = Secrets.store.get(Secrets.currentKeyId), Secrets.store.get(Secrets.sealKey(keyId)) != nil { return keyId }
        let keyId = "k1"
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        guard Secrets.store.set(Base64URL.encode(key), for: Secrets.sealKey(keyId)),
              Secrets.store.set(keyId, for: Secrets.currentKeyId)
        else { return nil }
        return keyId
    }

    var deviceIdText: String { Secrets.store.get(Secrets.deviceId) ?? "" }
}
