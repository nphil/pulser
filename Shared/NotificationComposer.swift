import Foundation
import InboxCore
import Intents
@preconcurrency import UserNotifications

/// PLAN 5.5 steps 1 to 5 and 7: open the seal, name the channel, compose, write the files, register the buttons, estimate
/// the badge. Every failure returns the content as it arrived. Runs inside the extension's expiring activity.
enum NotificationComposer {
    static func compose(base: UNNotificationContent, envelope: PushEnvelope?) -> UNNotificationContent {
        var finding = ProbeFinding(
            time: Date(), keychainFound: false, appGroupFileFound: false, challengesEqual: false, avatarRead: false,
            styleApplied: false, note: "", opened: false)
        let challenge = ProbeStore.readChallenge()
        let file = SharedFiles.read("probe.json", in: "Snapshot")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }?["challenge"]
        finding.keychainFound = challenge != nil
        finding.appGroupFileFound = file != nil
        finding.challengesEqual = challenge != nil && challenge == file
        defer { writeFinding(finding) }

        // 1. Open the seal.
        guard let envelope else {
            finding.note = "no sealed fields in this push"
            return base
        }
        guard let deviceId = Secrets.store.get(Secrets.deviceId) else {
            finding.note = "no device id in the keychain"
            return base
        }
        guard let keyText = Secrets.store.get(Secrets.sealKey(envelope.k)), let key = Base64URL.decode(keyText) else {
            finding.note = "no key \(envelope.k) in the keychain"
            return base
        }
        let event: SealedEvent
        do {
            event = try SealedPush.open(envelope, key: key, deviceId: deviceId)
        } catch {
            finding.note = "seal did not open: \(error)"
            return base
        }
        finding.opened = true
        guard event.ev == nil else { return base }

        // 2. The channel.
        let snapshot = SharedFiles.read("channels.json", in: "Snapshot").flatMap { try? JSONDecoder().decode(ChannelsSnapshot.self, from: $0) }
        let channel = snapshot?.channel(for: event.t) ?? .standard(topic: event.t)
        let origin = snapshot?.origin ?? ""
        let notificationId = Identifiers.notificationId(deviceId: deviceId, origin: origin, topic: event.t, logicalId: event.l)
        let now = Date()
        let local = LocalPolicy.adjust(
            pushed: event.lv, topic: event.t, priority: event.p, rules: snapshot?.rules, now: Int(now.timeIntervalSince1970))

        // 3. Compose.
        let content = (base.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let text = NotificationText.body(title: event.ti, message: event.m, tags: event.tg, truncated: event.tr == true)
        content.title = channel.name
        content.subtitle = ""
        content.body = text
        var info = content.userInfo
        info["e"] = event.e
        info["nid"] = notificationId
        content.userInfo = info
        let pushedRank = base.interruptionLevel.rawValue
        let rank = min(Self.rank(local.level), pushedRank)
        content.interruptionLevel = UNNotificationInterruptionLevel(rawValue: rank) ?? .active
        if local.silent || rank == UNNotificationInterruptionLevel.passive.rawValue { content.sound = nil }

        // 5. Buttons.
        if let definition = ActionCategory(actions: event.ac) {
            content.categoryIdentifier = CategoryRegistry.ensure(definition)
        }

        // 7. Badge estimate: the app's number plus new messages it has not counted yet.
        let state = SharedFiles.read("state.json", in: "Snapshot").flatMap { try? JSONDecoder().decode(StateSnapshot.self, from: $0) }
        content.badge = NSNumber(value: Self.badge(state: state, newNotificationId: notificationId, newLogicalId: event.l, topic: event.t))

        // 4. The files for the app: one event and one receipt, both new.
        let at = Int(now.timeIntervalSince1970 * 1000)
        let thread = base.threadIdentifier.isEmpty ? Identifiers.threadId(origin: origin, topic: event.t) : base.threadIdentifier
        // Action headers and bodies may be credentials: they go to the keychain, never into App Group files.
        let (sharedEvent, actionSecrets) = event.redactingActionSecrets()
        if !actionSecrets.isEmpty {
            let stored = (try? JSONEncoder().encode(actionSecrets)).flatMap { String(data: $0, encoding: .utf8) }
                .map { Secrets.store.set($0, for: ActionSecret.account(eventId: event.e)) } ?? false
            if !stored { finding.note = "could not keep action details in the keychain" }
        }
        let eventFile = EventFile(s: envelope.s, notificationId: notificationId, threadId: thread, at: at, event: sharedEvent)
        do {
            if let data = try? JSONEncoder().encode(eventFile) { try SharedFiles.writeNew(data, name: "\(safe(event.e)).json", in: "Events") }
            let receipt = ReceiptFile(s: envelope.s, e: event.e, at: at)
            if let data = try? JSONEncoder().encode(receipt) { try SharedFiles.writeNew(data, name: "\(UUID().uuidString).json", in: "Receipts") }
        } catch {
            finding.note = "could not write files: \(error.localizedDescription)"
        }

        // Channel picture (PLAN 5.7).
        let avatar = SharedFiles.read("\(safe(event.t)).png", in: "Avatars") ?? SharedFiles.read("default.png", in: "Avatars")
        finding.avatarRead = avatar != nil
        if snapshot?.channelIconsOnAlerts != false, channel.showIconOnAlerts, let avatar {
            do {
                let styled = try communicationStyle(content, avatar: avatar, channel: channel, topic: event.t, thread: thread, text: text)
                finding.styleApplied = true
                return styled
            } catch {
                finding.note = "style failed: \(error.localizedDescription)"
            }
        }
        return content
    }

    private static func rank(_ level: AlertLevel) -> UInt {
        switch level {
        case .passive: UNNotificationInterruptionLevel.passive.rawValue
        case .active: UNNotificationInterruptionLevel.active.rawValue
        case .timeSensitive: UNNotificationInterruptionLevel.timeSensitive.rawValue
        case .critical: UNNotificationInterruptionLevel.critical.rawValue
        }
    }

    /// The app's number, plus every event file (and this push) whose message the app does not already count as unread.
    static func badge(state: StateSnapshot?, newNotificationId: String, newLogicalId: String, topic: String) -> Int {
        var counted = Set(state?.unread ?? [])
        var extra = 0
        for name in SharedFiles.list("Events") where name.hasSuffix(".json") && !name.hasPrefix("probe-") {
            guard let data = SharedFiles.read(name, in: "Events"), let file = try? JSONDecoder().decode(EventFile.self, from: data),
                  file.event.ev == nil
            else { continue }
            if counted.insert(file.notificationId).inserted { extra += 1 }
        }
        if counted.insert(newNotificationId).inserted { extra += 1 }
        return (state?.badge ?? 0) + extra
    }

    /// The picture replaces the app icon; the sender name replaces the title (PLAN 5.7).
    private static func communicationStyle(
        _ base: UNNotificationContent, avatar: Data, channel: ChannelInfo, topic: String, thread: String, text: String
    ) throws -> UNNotificationContent {
        let handle = INPersonHandle(value: topic, type: .unknown)
        let sender = INPerson(
            personHandle: handle, nameComponents: nil, displayName: channel.name, image: INImage(imageData: avatar),
            contactIdentifier: nil, customIdentifier: topic)
        let intent = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: text, speakableGroupName: nil,
            conversationIdentifier: thread, serviceName: nil, sender: sender, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        let done = DispatchSemaphore(value: 0)
        interaction.donate { _ in done.signal() }
        _ = done.wait(timeout: .now() + 2)
        return try base.updating(from: intent)
    }

    private static func writeFinding(_ finding: ProbeFinding) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(finding) else { return }
        _ = try? SharedFiles.writeNew(data, name: "probe-\(Int(finding.time.timeIntervalSince1970 * 1000)).json", in: "Events")
    }

    /// Topics and event ids are plain characters already; this keeps a odd one from becoming a path.
    private static func safe(_ name: String) -> String {
        String(name.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
    }
}
