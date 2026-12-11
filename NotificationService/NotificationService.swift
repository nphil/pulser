import Intents
import UserNotifications

/// WP0.3 probe: reads the shared keychain, the App Group file and the avatar, builds the communication-style
/// notification (PLAN 5.7) and records what it found in `Events/probe-<time>.json`. Any failure delivers plain content.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let keychain = ProbeStore.readChallenge()
        let file = ProbeStore.read("probe.json", in: "Snapshot")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }?["challenge"]
        let avatar = ProbeStore.read("probe.png", in: "Avatars")

        var finding = ProbeFinding(
            time: Date(), keychainFound: keychain != nil, appGroupFileFound: file != nil,
            challengesEqual: keychain != nil && keychain == file, avatarRead: avatar != nil,
            styleApplied: false, note: "")
        var content: UNNotificationContent = request.content
        do {
            guard let avatar else { throw CocoaError(.fileReadNoSuchFile) }
            content = try Self.communicationStyle(request.content, avatar: avatar)
            finding.styleApplied = true
        } catch {
            finding.note = "style failed: \(error.localizedDescription)"
        }
        let name = "probe-\(Int(finding.time.timeIntervalSince1970 * 1000)).json"
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try ProbeStore.write(try encoder.encode(finding), to: name, in: "Events")
        } catch {}
        contentHandler(content)
    }

    override func serviceExtensionTimeWillExpire() {}

    private static func communicationStyle(_ base: UNNotificationContent, avatar: Data) throws -> UNNotificationContent {
        let handle = INPersonHandle(value: "probe", type: .unknown)
        let sender = INPerson(
            personHandle: handle, nameComponents: nil, displayName: "Probe", image: INImage(imageData: avatar),
            contactIdentifier: nil, customIdentifier: "probe")
        let message = base.body.isEmpty ? "Probe push received" : base.body
        let intent = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: message, speakableGroupName: nil,
            conversationIdentifier: "probe", serviceName: nil, sender: sender, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        let done = DispatchSemaphore(value: 0)
        interaction.donate { _ in done.signal() }
        _ = done.wait(timeout: .now() + 2)
        return try base.updating(from: intent)
    }
}
