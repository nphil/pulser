import InboxCore
import SwiftUI
import UIKit

/// What a channel's icon is: an SF Symbol, an emoji, or the picture the user chose (kept as the avatar file the extension reads).
enum ChannelIcon: Hashable, Sendable {
    case symbol(String)
    case emoji(String)
    case picture(topic: String, stamp: String)

    static let fallback = ChannelIcon.symbol("bell.fill")

    init(raw: String, topic: String) {
        if raw.hasPrefix("emoji:") {
            self = .emoji(String(raw.dropFirst("emoji:".count)))
        } else if raw.hasPrefix("image:") {
            self = .picture(topic: topic, stamp: String(raw.dropFirst("image:".count)))
        } else if raw.hasPrefix("symbol:") {
            self = .symbol(String(raw.dropFirst("symbol:".count)))
        } else {
            self = .fallback
        }
    }

    var raw: String {
        switch self {
        case .symbol(let name): "symbol:\(name)"
        case .emoji(let text): "emoji:\(text)"
        case .picture(_, let stamp): "image:\(stamp)"
        }
    }

    var pictureURL: URL? {
        guard case .picture(let topic, _) = self else { return nil }
        return SharedFiles.directory("Avatars")?.appendingPathComponent("\(topic).png")
    }
}

/// The rounded square of a channel: its colour at 19 % (dark) or 16 % (light), the glyph in the colour, an accent dot when unread.
struct IconTile: View, Equatable {
    let icon: ChannelIcon
    let hue: Int
    var size: CGFloat = Size.tile
    var radius: CGFloat = Radius.tile
    var unreadDot = false

    @Environment(\.theme) private var theme

    var body: some View {
        let tint = theme.tint(hue)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint.tile)
            glyph(tint)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topLeading) {
            if unreadDot {
                Circle().fill(theme.accent).frame(width: Size.dot, height: Size.dot)
                    .overlay { Circle().strokeBorder(theme.dotRing, lineWidth: 2.5).padding(-2.5) }
                    .offset(x: -3, y: -3)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glyph(_ tint: ChannelTint) -> some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(tint.colour)
        case .emoji(let text):
            Text(text).font(.system(size: size * 0.5))
        case .picture:
            PictureView(request: icon.pictureURL.map { ImageCache.Request(url: $0, maxPixel: Int(size * 3)) })
                .id(icon)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.icon == rhs.icon && lhs.hue == rhs.hue && lhs.size == rhs.size && lhs.radius == rhs.radius && lhs.unreadDot == rhs.unreadDot
    }
}

/// A file image decoded off the main thread, from the cache when it is there. `placeholder` is drawn until the picture arrives, so
/// the space never changes.
struct PictureView: View {
    let request: ImageCache.Request?
    var fill = true
    var placeholder = false

    @Environment(\.theme) private var theme
    @State private var image: UIImage?

    init(request: ImageCache.Request?, fill: Bool = true, placeholder: Bool = false) {
        self.request = request
        self.fill = fill
        self.placeholder = placeholder
        _image = State(initialValue: request.flatMap { ImageCache.shared.cached($0) })
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if placeholder {
                RoundedRectangle(cornerRadius: request?.radius ?? 0, style: .continuous).fill(theme.well)
            }
        }
        .task(id: request) {
            guard let request else { return }
            if image == nil { image = await ImageCache.shared.image(request) }
        }
    }
}
