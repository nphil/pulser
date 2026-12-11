import UIKit
import QuartzCore

/// Shared feedback generators kept warm for low latency. Selection ticks are limited to one per 12 ms.
@MainActor
enum Haptics {
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static var lastTick: CFTimeInterval = 0

    /// The picker-style tick for choosing among discrete options (theme tiles, colours, filter).
    static func selection() {
        let now = CACurrentMediaTime()
        guard now - lastTick >= 0.012 else { return }
        lastTick = now
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    /// A change was made and confirmed (copied, marked read, sent).
    static func success() {
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }

    /// A change failed.
    static func error() {
        notificationGenerator.notificationOccurred(.error)
        notificationGenerator.prepare()
    }

    static func tap() {
        lightGenerator.impactOccurred()
        lightGenerator.prepare()
    }
}
