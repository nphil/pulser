import InboxCore
import SwiftUI
import UIKit

/// A theme as it really looks, drawn once into a bitmap (ThemeSwatch) and cached: its backdrop, a card with the theme's fill, rim and
/// text, and three swatches (the accent and two channel hues). A static image, so a grid of 20 costs nothing while it scrolls.
struct ThemePreview: View {
    let theme: Theme
    @Environment(\.theme) private var active
    @State private var image: UIImage?

    init(theme: Theme) {
        self.theme = theme
        _image = State(initialValue: ThemeSwatch.cached(theme))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.theme, style: .continuous)
        ZStack {
            theme.canvas
            if let image { Image(uiImage: image).resizable() }
        }
        .aspectRatio(ThemeSwatch.size.width / ThemeSwatch.size.height, contentMode: .fit)
        .clipShape(shape)
        .overlay { shape.strokeBorder(active.hairline, lineWidth: 1) }
        .task(id: theme.id) {
            if image == nil { image = await ThemeSwatch.image(theme) }
        }
        .accessibilityHidden(true)
    }
}

/// Draws and keeps the theme previews. Drawing is plain UIKit, so it runs off the main thread.
enum ThemeSwatch {
    static let size = CGSize(width: 124, height: 92)

    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        return cache
    }()

    private static func key(_ theme: Theme) -> NSString { "\(theme.id)|\(theme.mode.rawValue)" as NSString }

    static func cached(_ theme: Theme) -> UIImage? { cache.object(forKey: key(theme)) }

    static func image(_ theme: Theme) async -> UIImage {
        if let hit = cached(theme) { return hit }
        let image = await Task.detached(priority: .userInitiated) { SendableImage(render(theme)) }.value.image
        cache.setObject(image, forKey: key(theme))
        return image
    }

    nonisolated static func render(_ theme: Theme) -> UIImage {
        let size = size, roles = theme.roles, dark = theme.mode == .dark
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let backdrop = BackdropCache.render(theme, size)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            backdrop.draw(in: CGRect(origin: .zero, size: size))
            // The card, as the app draws it: its fill over the backdrop and a one-point rim.
            let card = CGRect(x: 8, y: 9, width: size.width - 16, height: 50)
            let path = UIBezierPath(roundedRect: card, cornerRadius: 11)
            let fill = dark ? roles.glass : roles.glass.withAlpha(max(roles.glass.alpha, Theme.lightCardFill))
            fill.uiColor.setFill()
            path.fill()
            cg.saveGState()
            cg.setStrokeColor(roles.edge.cgColor)
            cg.setLineWidth(1)
            UIBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 10.5).stroke()
            cg.restoreGState()
            // The unread dot, a title in ink and a line in the quieter ink.
            roles.accent.uiColor.setFill()
            UIBezierPath(ovalIn: CGRect(x: card.minX + 9, y: card.minY + 10, width: 7, height: 7)).fill()
            ("Channel title" as NSString).draw(
                in: CGRect(x: card.minX + 21, y: card.minY + 7, width: card.width - 28, height: 14),
                withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: roles.ink.uiColor,
                                 .paragraphStyle: truncating])
            ("Message preview" as NSString).draw(
                in: CGRect(x: card.minX + 21, y: card.minY + 24, width: card.width - 28, height: 13),
                withAttributes: [.font: UIFont.systemFont(ofSize: 9.5), .foregroundColor: roles.ink2.uiColor, .paragraphStyle: truncating])
            pill(roles.ink3.withAlpha(0.5), CGRect(x: card.minX + 21, y: card.minY + 39, width: 36, height: 4))
            // Three swatches: the accent and two channel hues.
            let tints = [roles.accent] + [4, 8].map { index -> RGBA in
                let c = ChannelColour.rgb(index: index, dark: dark)
                return RGBA(red: c.r, green: c.g, blue: c.b, alpha: 1)
            }
            for (n, colour) in tints.enumerated() {
                let rect = CGRect(x: 10 + CGFloat(n) * 23, y: card.maxY + 9, width: 19, height: 12)
                colour.uiColor.setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: 6).fill()
                cg.setStrokeColor(roles.edge.cgColor)
                cg.setLineWidth(0.5)
                UIBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), cornerRadius: 5.75).stroke()
            }
        }
    }

    private nonisolated static var truncating: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }

    private nonisolated static func pill(_ colour: RGBA, _ rect: CGRect) {
        colour.uiColor.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2).fill()
    }
}

/// A selectable theme: the preview, its name, and when chosen an accent ring plus a corner dot, so the choice never rests on colour alone.
struct ThemeTile: View {
    let theme: Theme
    let isSelected: Bool
    let select: @MainActor () -> Void

    @Environment(\.theme) private var active

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                ThemePreview(theme: theme)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Radius.theme, style: .continuous)
                                .stroke(active.accent, lineWidth: 2.5).padding(-1.25)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Circle().fill(active.accent).frame(width: 16, height: 16).padding(6).accessibilityHidden(true)
                        }
                    }
                Text(theme.name).font(.caption.weight(.medium)).foregroundStyle(isSelected ? active.ink : active.ink2)
                    .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("theme.\(theme.id)")
    }
}
