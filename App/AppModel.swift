import Foundation
import InboxCore
import InboxStore
import InboxSync
import Network
import Observation
import UIKit
@preconcurrency import UserNotifications

/// The app's state and the effects around it. Decisions live in `InboxCore`, storage in `InboxStore`, the sync loop,
/// registration and downloads in `InboxSync`; this connects them to the phone.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    static let pageSize = 200

    private(set) var settings: AppSettings
    private(set) var link: LinkState = .stopped
    private(set) var rows: [MessageRow] = []
    private(set) var hasMore = false
    private(set) var searchResults: [MessageRow]?
    private(set) var channels: [ChannelSummary] = []
    /// The Channels screen's tiles and rows, split and built off the main thread; unchanged when the channels did not change.
    private(set) var channelsLayout = ChannelsLayout(channels: [])
    private(set) var unread = 0
    /// Unread messages of high or urgent priority.
    private(set) var attention = 0
    /// The inbox as days of cards and bundles, built off the main thread. Empty until the first page has loaded.
    private(set) var inboxDays: [InboxDay] = []
    private(set) var inboxLoaded = false
    /// The first message id of each bundle the user opened.
    private(set) var expandedBundles: Set<Int64> = []
    /// When the relay last answered; the offline banner says how old the list is.
    private(set) var lastLiveAt: Date?
    private(set) var ntfyReachable: Bool?
    private(set) var appleToken = ""
    private(set) var registrationNote = "Not registered yet."
    private(set) var registrationPending = false
    private(set) var testNote = ""
    private(set) var isSendingTest = false
    private(set) var isConnecting = false
    private(set) var storeProblem: String?
    var setupError: String?
    /// A message to show, set when the user taps a notification.
    var pendingOpen: Int64?

    var filter: InboxFilter = .all {
        didSet {
            guard filter != oldValue else { return }
            pageLimit = Self.pageSize
            restartInbox()
        }
    }

    var searchText = "" {
        didSet { runSearch() }
    }

    @ObservationIgnored let store: InboxStore
    @ObservationIgnored private var pageLimit = AppModel.pageSize
    @ObservationIgnored private var inboxTask: Task<Void, Never>?
    @ObservationIgnored private var channelsTask: Task<Void, Never>?
    @ObservationIgnored private var unreadTask: Task<Void, Never>?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored private var attentionTask: Task<Void, Never>?
    @ObservationIgnored private var layoutGeneration = 0
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var services: Services?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var purged = false
    @ObservationIgnored private var homeSeen = false

    private struct Services {
        let engine: SyncEngine
        let registration: RegistrationCoordinator
        let attachments: AttachmentCoordinator
    }

    private init() {
        if AppEnvironment.isFake { AppEnvironment.prepareFake() }
        settings = SettingsStore.load()
        ThumbMetrics.configure(screenWidth: UIScreen.main.bounds.width)
        if let opened = try? InboxStore.open(at: AppFiles.databaseURL) {
            store = opened
        } else {
            // The messages cannot be kept on disk this time; the app still works and says so.
            store = try! InboxStore.inMemory()
            storeProblem = "The message database could not be opened. Messages will not be kept after you close the app."
        }
        #if DEBUG
        if Fixtures.isPerf { Fixtures.seedPerf(store: store, settings: &settings) } else if Fixtures.isOn { Fixtures.seed(store: store, settings: &settings) }
        if AppEnvironment.isFake, UserDefaults.standard.bool(forKey: "fakeOffline") {
            link = .away
            lastLiveAt = Date().addingTimeInterval(-300)
        }
        if AppEnvironment.isFake, UserDefaults.standard.bool(forKey: "fakeStoreProblem") {
            storeProblem = "The message database could not be opened. Messages will not be kept after you close the app."
        }
        #endif
        if let legacy = settings.legacyTopics {
            if let origin = settings.ntfyOrigin, !legacy.isEmpty { try? store.setSubscribed(origin: origin, topics: legacy) }
            settings.legacyTopics = nil
            SettingsStore.save(settings)
        }
    }

    var isPaired: Bool { settings.paired }

    /// The one calm line of PLAN section 3.
    var statusLine: String {
        switch link {
        case .live: "Connected to home."
        case .away: "Away from home. History catches up on home Wi-Fi or Tailscale."
        case .connecting, .stopped: "Checking the relay…"
        }
    }

    /// Channels whose older history could not be fetched completely.
    var incompleteChannels: [ChannelRecord] { channels.map(\.channel).filter { $0.historyIncompleteBefore != nil && $0.subscribed } }

    // MARK: launch and foreground (PLAN 5.4)

    func start() async {
        guard settings.paired else { return }
        beginObserving()
        configureServices()
        startMonitoring()
        if !AppEnvironment.isFake { UIApplication.shared.registerForRemoteNotifications() }
        purgeOnce()
        writeSnapshot()
        await services?.engine.refresh()
    }

    private func purgeOnce() {
        guard !purged else { return }
        purged = true
        try? store.expireAttachments()
        let days: Int? = settings.retentionDays > 0 ? settings.retentionDays : nil
        for path in (try? store.purge(olderThanDays: days)) ?? [] { AppFiles.remove(path) }
    }

    private func startMonitoring() {
        guard monitor == nil, !AppEnvironment.isFake else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in
            Task { @MainActor in await AppModel.shared.services?.engine.nudge() }
        }
        monitor.start(queue: DispatchQueue(label: "net.path", qos: .utility))
        self.monitor = monitor
    }

    private func configureServices() {
        guard services == nil, settings.paired, let ntfyOrigin = settings.ntfyOrigin else { return }
        if !AppEnvironment.isFake { FileTransfers.shared.reconnect() }
        let store = store
        let relay = makeClient()
        let ntfy = NtfyHTTP(origin: ntfyOrigin, token: { Secrets.store.get(Secrets.ntfyToken) })
        let registration = RegistrationCoordinator(
            store: store, relay: relay,
            device: {
                let permissions = await AppModel.currentPermissions()
                return await MainActor.run { AppModel.shared.registrationDevice(permissions) }
            })
        let attachments = AttachmentCoordinator(
            store: store, downloader: FileTransfers.shared,
            policy: {
                await MainActor.run {
                    let model = AppModel.shared
                    return AttachmentPolicy(
                        atHome: model.homeSeen, setting: model.settings.autoDownload,
                        loadOtherSites: model.settings.loadOtherSites, ntfyOrigin: model.settings.ntfyOrigin)
                }
            },
            removeFile: { AppFiles.remove($0) })
        let engine = SyncEngine(
            store: store, relay: relay, ntfy: ntfy, folder: SharedFolder(), keys: KeychainSealKeys(),
            options: SyncOptions(ntfyOrigin: ntfyOrigin),
            rules: {
                let channels = ((try? store.channels()) ?? []).filter(\.subscribed)
                return RulesBuilder.table(
                    defaults: RuleTable.standard.defaults, channels: channels.map(\.ruleInput), now: InboxStore.now())
            },
            onState: { state in Task { @MainActor in AppModel.shared.linkChanged(state) } },
            onApplied: { result in Task { @MainActor in await AppModel.shared.applied(result) } },
            onHome: { await AppModel.shared.homeReached() })
        services = Services(engine: engine, registration: registration, attachments: attachments)
        Task { await engine.start() }
    }

    private func linkChanged(_ state: LinkState) {
        #if DEBUG
        if AppEnvironment.isFake, UserDefaults.standard.bool(forKey: "fakeOffline") {
            link = .away
            lastLiveAt = Date().addingTimeInterval(-300)
            return
        }
        #endif
        link = state
        if state == .live { lastLiveAt = Date() }
        if state == .away { homeSeen = false }
    }

    private func applied(_ result: ApplyResult) async {
        for path in result.removedPaths { AppFiles.remove(path) }
        if result.changed { await services?.attachments.scan() }
    }

    private func homeReached() async {
        homeSeen = true
        await reconcileRegistration()
        await services?.attachments.scan()
    }

    // MARK: observing the database

    private func beginObserving() {
        guard !observing else { return }
        observing = true
        restartInbox()
        let store = store
        channelsTask = Task { [weak self] in
            do {
                for try await value in store.observeChannels() {
                    let layout = await Task.detached(priority: .userInitiated) {
                        let layout = ChannelsLayout(channels: value)
                        ImageCache.shared.prefetch(layout.prefetchRequests())
                        return layout
                    }.value
                    guard let self else { return }
                    if channels != value { channels = value }
                    if channelsLayout != layout { channelsLayout = layout }
                    writeSnapshot()
                }
            } catch { self?.storeProblem = error.localizedDescription }
        }
        unreadTask = Task { [weak self] in
            do {
                for try await value in store.observeUnreadCount() {
                    self?.unread = value
                    self?.updateBadge()
                    self?.writeSnapshot()
                }
            } catch { self?.storeProblem = error.localizedDescription }
        }
        attentionTask = Task { [weak self] in
            do {
                for try await value in store.observeAttentionCount() { self?.attention = value }
            } catch { self?.storeProblem = error.localizedDescription }
        }
    }

    private func restartInbox() {
        guard observing else { return }
        inboxTask?.cancel()
        let store = store, filter = filter, limit = pageLimit
        inboxTask = Task { [weak self] in
            do {
                for try await page in store.observeInbox(filter: filter, limit: limit) {
                    self?.rows = page.rows
                    self?.hasMore = page.next != nil
                    await self?.rebuildDays()
                }
            } catch { self?.storeProblem = error.localizedDescription }
        }
    }

    /// Cards and bundles for the current rows, built on a background thread; a newer build replaces an older one.
    private func rebuildDays() async {
        layoutGeneration += 1
        let mine = layoutGeneration
        let rows = rows, store = store, open = expandedBundles, now = InboxStore.now()
        let days = await Task.detached(priority: .userInitiated) {
            let days = InboxModels.days(rows: rows, store: store, open: open, bundling: true, now: now)
            ImageCache.shared.prefetch(days.prefetchRequests())
            return days
        }.value
        guard mine == layoutGeneration else { return }
        inboxDays = days
        inboxLoaded = true
    }

    func toggleBundle(_ anchor: Int64) {
        if expandedBundles.contains(anchor) { expandedBundles.remove(anchor) } else { expandedBundles.insert(anchor) }
        Task { await rebuildDays() }
    }

    func loadMore() {
        guard hasMore else { return }
        pageLimit += Self.pageSize
        restartInbox()
    }

    private func runSearch() {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            searchResults = nil
            return
        }
        let store = store
        Task {
            let found = await Task.detached(priority: .userInitiated) { (try? store.search(text)) ?? [] }.value
            if text == searchText.trimmingCharacters(in: .whitespacesAndNewlines) { searchResults = found }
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
        next.deviceName = UIDevice.current.name
        // After a reinstall the keychain still holds the old relay token: showing it to the same relay keeps the
        // subscriptions and the journal. Never to another server.
        let oldToken = Secrets.store.get(Secrets.relayOrigin) == relayOrigin ? Secrets.store.get(Secrets.relayToken) : nil
        do {
            let client = GatewayClient(origin: relayOrigin, deviceId: deviceId, token: oldToken)
            let reply = try await client.pair(code: code, deviceName: next.deviceName)
            guard Secrets.store.set(reply.token, for: Secrets.relayToken), Secrets.store.set(relayOrigin, for: Secrets.relayOrigin) else {
                setupError = "The relay accepted the code, but the keychain would not save the access it gave. Make a new pairing code and try again."
                return
            }
        } catch RelayFailure.unreachable {
            setupError = "The relay cannot be reached. Join the home Wi-Fi or turn Tailscale on, then try again."
            return
        } catch RelayFailure.status(let status, let code) {
            setupError = status == 403 && code == "pairing_invalid"
                ? "That code is not valid, was used already, or has expired."
                : "The relay refused the pairing (\(code ?? "HTTP \(status)"))."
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
        do {
            try store.setSubscribed(origin: ntfyOrigin, topics: Array(Topics.parse(topicsText).prefix(Topics.maximum)))
        } catch {
            setupError = "The channels could not be saved: \(error.localizedDescription)"
            return
        }
        await services?.engine.stop()
        services = nil
        next.paired = true
        settings = next
        SettingsStore.save(settings)
        await requestPermission()
        await start()
    }

    private func requestPermission() async {
        guard !AppEnvironment.isFake else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        UIApplication.shared.registerForRemoteNotifications()
    }

    // MARK: registration (PLAN 5.5)

    func appleTokenReceived(_ hex: String) {
        guard hex != appleToken else { return }
        appleToken = hex
        Task {
            configureServices()
            await reconcileRegistration()
        }
    }

    /// What the relay should know about this phone right now.
    private func registrationDevice(_ permissions: Permissions) -> RegistrationDevice? {
        guard settings.paired, let ntfyOrigin = settings.ntfyOrigin,
              let keyId = Secrets.store.get(Secrets.currentKeyId), let key = Secrets.store.get(Secrets.sealKey(keyId))
        else { return nil }
        return RegistrationDevice(
            appVersion: AppEnvironment.appVersion, bundleId: Bundle.main.bundleIdentifier ?? "",
            name: settings.deviceName.isEmpty ? nil : settings.deviceName,
            apple: appleToken.isEmpty ? nil : AppleRegistration(token: appleToken, environment: Self.apsEnvironment()),
            permissions: permissions, sealing: SealingRegistration(key: key, keyId: keyId), ntfyOrigin: ntfyOrigin)
    }

    func reconcileRegistration(force: Bool = false) async {
        guard let registration = services?.registration else { return }
        switch await registration.reconcile(force: force) {
        case .notConfigured: registrationNote = "Not set up yet."
        case .upToDate:
            if registrationNote == "Not registered yet." || registrationNote.hasPrefix("Waiting") { registrationNote = "Registered." }
        case .queued: registrationNote = "Waiting for home: the registration is sent when the relay can be reached."
        case .registered(let accepted, let rejected):
            let refused = rejected.isEmpty ? "" : " Refused: " + rejected.map { "\($0.topic) (\($0.reason))" }.joined(separator: ", ") + "."
            registrationNote = "Registered, \(accepted.count) channels.\(refused)"
        case .failed(let reason): registrationNote = "The relay refused the registration (\(reason))."
        case .merged: break
        }
        registrationPending = await registration.isPending()
    }

    nonisolated static func currentPermissions() async -> Permissions {
        if AppEnvironment.isFake {
            let denied = UserDefaults.standard.bool(forKey: "fakePermissionDenied")
            return Permissions(alerts: !denied, timeSensitive: !denied)
        }
        let s = await UNUserNotificationCenter.current().notificationSettings()
        let allowed = [.authorized, .provisional, .ephemeral].contains(s.authorizationStatus)
        return Permissions(alerts: allowed && s.alertSetting != .disabled, timeSensitive: s.timeSensitiveSetting == .enabled)
    }

    /// The push environment of this build, from its embedded profile; TestFlight and App Store builds are production.
    static func apsEnvironment() -> String {
        ProbeModel.embeddedApsEnvironment() == "development" ? "development" : "production"
    }

    // MARK: channels

    func follow(_ text: String) {
        let added = Topics.parse(text)
        guard !added.isEmpty else { return }
        var seen = Set<String>()
        setTopics((((try? store.subscribedTopics()) ?? []) + added).filter { seen.insert($0).inserted })
    }

    func unfollow(topic: String) {
        setTopics(((try? store.subscribedTopics()) ?? []).filter { $0 != topic })
    }

    private func setTopics(_ topics: [String]) {
        guard let origin = settings.ntfyOrigin else { return }
        do { try store.setSubscribed(origin: origin, topics: Array(topics.prefix(Topics.maximum))) } catch {
            storeProblem = error.localizedDescription
            return
        }
        Task {
            await services?.engine.topicsChanged()
            await reconcileRegistration()
        }
    }

    func updateChannel(_ id: Int64, _ edit: ChannelEdit) {
        do { try store.updateChannel(id: id, edit) } catch {
            storeProblem = error.localizedDescription
            return
        }
        // The picture on alerts follows the channel's symbol and colour: draw it again (a chosen picture is kept).
        if edit.icon != nil || edit.hue != nil, let record = try? store.channel(id: id) {
            AvatarRenderer.refresh(topic: record.topic, icon: record.icon, hue: record.hue)
        }
        Task { await reconcileRegistration() }
        writeSnapshot()
    }

    /// A picture chosen for a channel: scaled to fill 256 px, saved as the channel's alert picture and shown in the app.
    func setPicture(_ id: Int64, _ image: UIImage) {
        guard let record = try? store.channel(id: id), let data = AvatarRenderer.pictureData(image) else { return }
        try? SharedFiles.replace(data, name: "\(record.topic).png", in: "Avatars")
        if let url = ChannelIcon.picture(topic: record.topic, stamp: "").pictureURL { ImageCache.shared.evict(url) }
        updateChannel(id, ChannelEdit(icon: "image:\(InboxStore.now())"))
    }

    func mute(_ id: Int64, _ choice: MuteChoice) {
        updateChannel(id, ChannelEdit(muteUntil: Optional<Int?>.some(choice.until(now: InboxStore.now(), calendar: .current))))
    }

    func clearHistory(channel id: Int64) {
        for path in (try? store.clearChannelHistory(channel: id)) ?? [] { AppFiles.remove(path) }
    }

    // MARK: settings

    func setRetention(days: Int) {
        settings.retentionDays = days
        SettingsStore.save(settings)
        purged = false
        purgeOnce()
    }

    func setAutoDownload(_ value: AutoDownload) {
        settings.autoDownload = value
        SettingsStore.save(settings)
        Task { await services?.attachments.scan() }
    }

    func setChannelIconsOnAlerts(_ value: Bool) {
        settings.channelIconsOnAlerts = value
        SettingsStore.save(settings)
        Task { await reconcileRegistration() }
    }

    func setLoadOtherSites(_ value: Bool) {
        settings.loadOtherSites = value
        SettingsStore.save(settings)
        Task { await services?.attachments.scan() }
    }

    func checkNtfy() async {
        guard let origin = settings.ntfyOrigin else { return }
        ntfyReachable = await NtfyClient.healthy(origin: origin, token: Secrets.store.get(Secrets.ntfyToken))
    }

    // MARK: test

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
                await services?.engine.refresh()
                if let page = try? store.inboxPage(limit: 20), page.rows.contains(where: { $0.seq == seq && $0.topic.hasSuffix("-test") }) {
                    testNote = "It arrived."
                    return
                }
            }
            testNote = "Sent. It has not arrived yet; check that notifications are on."
        } catch RelayFailure.unreachable {
            testNote = "The relay cannot be reached from here."
        } catch RelayFailure.status(let status, let code) {
            testNote = status == 429 ? "Too many tests. Wait a minute." : "The relay refused the test (\(code ?? "HTTP \(status)"))."
        } catch {
            testNote = "The relay's answer could not be read."
        }
    }

    // MARK: messages

    func markRead(_ id: Int64) { try? store.markRead(id: id) }
    func markUnread(_ id: Int64) { try? store.markUnread(id: id) }
    func markAllRead(channel: Int64? = nil) { try? store.markAllRead(channel: channel) }

    func delete(_ id: Int64) {
        if let path = try? store.deleteMessage(id: id) { AppFiles.remove(path) }
    }

    // MARK: attachments (PLAN 5.8)

    func downloadAttachment(_ messageId: Int64) {
        Task { _ = await services?.attachments.request(messageId: messageId) }
    }

    func cancelAttachment(_ messageId: Int64) {
        Task { await services?.attachments.cancel(messageId: messageId) }
    }

    func attachmentFinished(messageId: Int64, path: String, result: DownloadResult) async {
        configureServices()
        await services?.attachments.finished(messageId: messageId, path: path, result: result)
    }

    /// How many downloaded files there are and their size, read off the main thread.
    func downloadsUsage() async -> (count: Int, bytes: Int)? {
        let store = store
        return await Task.detached(priority: .utility) { try? store.downloadsUsage() }.value
    }

    func clearDownloads() {
        for path in (try? store.clearDownloads()) ?? [] { AppFiles.remove(path) }
    }

    // MARK: notification taps

    func handleResponse(action: String, eventId: String?) async {
        configureServices()
        await services?.engine.refresh()
        guard let eventId, let detail = try? store.message(eventId: eventId) else { return }
        try? store.markRead(id: detail.row.id)
        pendingOpen = detail.row.id
        let buttons = detail.actions.enumerated().filter { $0.element.isSupported }.prefix(ActionCategory.maxButtons)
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

    // MARK: snapshot for the extension, badge

    /// One write at a time, in order, so an older picture never replaces a newer one.
    private func writeSnapshot() {
        guard settings.paired else { return }
        let settings = settings, store = store, coordinator = services?.registration
        let previous = snapshotTask
        snapshotTask = Task {
            await previous?.value
            let rules = (try? await coordinator?.currentRules(defaults: RuleTable.standard.defaults)) ?? .standard
            await Task.detached(priority: .utility) {
                let channels = ((try? store.channels()) ?? []).filter(\.subscribed)
                let unread = (try? store.unreadNotificationIds()) ?? []
                let badge = (try? store.unreadCount()) ?? unread.count
                SnapshotWriter.write(settings: settings, channels: channels, rules: rules, unread: unread, badge: badge)
            }.value
        }
    }

    private func updateBadge() {
        guard !AppEnvironment.isFake else { return }
        let count = unread
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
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
