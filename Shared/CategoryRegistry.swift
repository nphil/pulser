import Foundation
import InboxCore
@preconcurrency import UserNotifications

/// Action-button categories (PLAN 5.6). The permanent `actions.open` category is the fallback; every distinct set of
/// buttons gets its own category `a.<hex>`, defined in `Categories/<id>.json` so the app can register all of them again.
enum CategoryRegistry {
    static let keepMostRecent = 64

    static func openCategory() -> UNNotificationCategory {
        let action = UNNotificationAction(identifier: ActionCategory.openButtonId, title: "Actions…", options: [.foreground])
        return UNNotificationCategory(identifier: ActionCategory.openCategoryId, actions: [action], intentIdentifiers: [], options: [])
    }

    static func category(_ definition: ActionCategory) -> UNNotificationCategory {
        let actions = definition.buttons.map { button in
            UNNotificationAction(
                identifier: button.id, title: button.title,
                options: button.kind == "http" ? [.foreground, .authenticationRequired] : [.foreground])
        }
        return UNNotificationCategory(identifier: definition.id, actions: actions, intentIdentifiers: [], options: [])
    }

    /// App, at every launch: the fallback plus every saved set (the 64 newest), merged into what is registered.
    static func registerAtLaunch() async {
        let center = UNUserNotificationCenter.current()
        var all = await center.notificationCategories()
        all.insert(openCategory())
        for definition in savedDefinitions() { all.insert(category(definition)) }
        center.setNotificationCategories(all)
    }

    private static func savedDefinitions() -> [ActionCategory] {
        guard let dir = SharedFiles.directory("Categories") else { return [] }
        let names = SharedFiles.list("Categories").filter { $0.hasSuffix(".json") }
        let dated = names.map { name -> (String, Date) in
            let attrs = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(name).path)
            return (name, (attrs?[.modificationDate] as? Date) ?? .distantPast)
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(keepMostRecent).compactMap { name, _ in
            SharedFiles.read(name, in: "Categories").flatMap { try? JSONDecoder().decode(ActionCategory.self, from: $0) }
        }
    }

    /// Extension: makes sure the category for this button set is registered and returns its id; the fallback id when it
    /// cannot be confirmed within 3 seconds.
    static func ensure(_ definition: ActionCategory) -> String {
        if let data = try? JSONEncoder().encode(definition) {
            _ = try? SharedFiles.writeNew(data, name: "\(definition.id).json", in: "Categories")
        }
        let center = UNUserNotificationCenter.current()
        var all = current(center, timeout: 3)
        if all.contains(where: { $0.identifier == definition.id }) { return definition.id }
        all.insert(openCategory())
        all.insert(category(definition))
        center.setNotificationCategories(all)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if current(center, timeout: 1).contains(where: { $0.identifier == definition.id }) { return definition.id }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return ActionCategory.openCategoryId
    }

    private final class Box: @unchecked Sendable {
        var categories: Set<UNNotificationCategory> = []
    }

    private static func current(_ center: UNUserNotificationCenter, timeout: TimeInterval) -> Set<UNNotificationCategory> {
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        center.getNotificationCategories { set in
            box.categories = set
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeout)
        return box.categories
    }
}
