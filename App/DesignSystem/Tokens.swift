import CoreGraphics

/// Space, size and radius tokens.
enum Space {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s7: CGFloat = 32
    static let s8: CGFloat = 40

    /// Screen inset, added to the safe area, never instead of it.
    static let inset: CGFloat = 16
}

enum Size {
    static let target: CGFloat = 48
    static let rowMin: CGFloat = 56
    /// Minimum theme-tile width in the adaptive grid: 3 columns at 390 pt, fewer as text grows.
    static let gridMin: CGFloat = 104
    /// The icon tile of a card and of a list row, and of the channel page's header.
    static let tile: CGFloat = 40
    static let heroTile: CGFloat = 64
    /// A card's action button.
    static let action: CGFloat = 36
    static let pill: CGFloat = 22
    /// The unread dot on a tile corner.
    static let dot: CGFloat = 11
    /// Thumbnails: on a card, and the preview in the message sheet.
    static let thumb: CGFloat = 160
    static let preview: CGFloat = 260
    /// The channel picture file the extension reads (PLAN 5.7).
    static let avatar: CGFloat = 256
}

enum Radius {
    static let sheet: CGFloat = 28
    static let card: CGFloat = 24
    static let tile: CGFloat = 12
    static let heroTile: CGFloat = 19
    static let row: CGFloat = 18
    static let control: CGFloat = 14
    static let theme: CGFloat = 16

    /// Inner radius for a shape inset inside another.
    static func inner(_ outer: CGFloat, inset: CGFloat) -> CGFloat {
        max(outer - inset, 6)
    }
}
