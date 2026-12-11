import SwiftUI

/// Motion tokens. Layout that moves is a critically damped spring; Reduce Motion swaps it for a short fade.
enum Motion {
    static func spring(reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.12) : .spring(response: 0.26, dampingFraction: 1)
    }

    /// A text or glyph swap.
    static let label = Animation.easeInOut(duration: 0.12)

    /// Switching theme: one cross-fade, never a staggered change.
    static func theme(reduceMotion: Bool) -> Animation {
        .easeInOut(duration: reduceMotion ? 0.12 : 0.25)
    }
}
