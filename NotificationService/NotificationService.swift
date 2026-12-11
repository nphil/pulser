import InboxCore
@preconcurrency import UserNotifications

/// Hands the content back exactly once, either composed or, when time runs out, as it arrived.
private final class Delivery: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((UNNotificationContent) -> Void)?
    let base: UNNotificationContent

    init(base: UNNotificationContent, handler: @escaping (UNNotificationContent) -> Void) {
        self.base = base
        self.handler = handler
    }

    func finish(with content: UNNotificationContent?) {
        lock.lock()
        let handler = self.handler
        self.handler = nil
        lock.unlock()
        handler?(content ?? base)
    }
}

/// PLAN 5.5: the thin entry point. `NotificationComposer` (Shared) does the work inside an expiring activity.
final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private var delivery: Delivery?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let delivery = Delivery(base: request.content, handler: contentHandler)
        self.delivery = delivery
        let envelope = PushEnvelope(userInfo: request.content.userInfo)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "compose alert") { expired in
            if expired {
                delivery.finish(with: nil)
                return
            }
            delivery.finish(with: NotificationComposer.compose(base: delivery.base, envelope: envelope))
        }
    }

    override func serviceExtensionTimeWillExpire() { delivery?.finish(with: nil) }
}
