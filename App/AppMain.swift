import SwiftUI
import UIKit
@preconcurrency import UserNotifications

@main
struct AppMain: SwiftUI.App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView(model: AppModel.shared)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !AppEnvironment.isFake {
            UNUserNotificationCenter.current().delegate = NotificationRouter.shared
            // PLAN 5.6: the fallback category and every saved button set are registered at every launch.
            Task { await CategoryRegistry.registerAtLaunch() }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        ProbeModel.shared.token = hex
        AppModel.shared.appleTokenReceived(hex)
    }

    /// iOS relaunched the app because a background download finished: the delegate callbacks record it.
    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void
    ) {
        FileTransfers.shared.backgroundCompletion = completionHandler
        FileTransfers.shared.reconnect()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        ProbeModel.shared.registrationError = error.localizedDescription
    }
}

/// Shows alerts while the app is open and routes taps on an alert or one of its buttons.
@MainActor
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let eventId = response.notification.request.content.userInfo["e"] as? String
        await AppModel.shared.handleResponse(action: action, eventId: eventId)
    }
}
