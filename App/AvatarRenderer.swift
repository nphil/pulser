import InboxCore
import UIKit

/// The picture shown on a channel's alerts (PLAN 5.7): 256 px, square, opaque, a solid tile in the channel's hue with a
/// white glyph in the middle 62 %.
enum AvatarRenderer {
    static func png(icon: String, hue: Int) -> Data? {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let tile = Hue.rgb(index: hue)
        let color = UIColor(red: tile.r, green: tile.g, blue: tile.b, alpha: 1)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            if icon.hasPrefix("emoji:") {
                let text = NSAttributedString(
                    string: String(icon.dropFirst("emoji:".count).prefix(2)), attributes: [.font: UIFont.systemFont(ofSize: 120)])
                let box = text.size()
                text.draw(at: CGPoint(x: (size.width - box.width) / 2, y: (size.height - box.height) / 2))
            } else {
                let name = icon.hasPrefix("symbol:") ? String(icon.dropFirst("symbol:".count)) : "bell.fill"
                let config = UIImage.SymbolConfiguration(pointSize: 112, weight: .semibold)
                let symbol = UIImage(systemName: name, withConfiguration: config) ?? UIImage(systemName: "bell.fill", withConfiguration: config)
                if let symbol = symbol?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    let fit = min(1, 159 / max(symbol.size.width, symbol.size.height))
                    let w = symbol.size.width * fit, h = symbol.size.height * fit
                    symbol.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
                }
            }
        }
        return image.pngData()
    }
}

/// Writes what the extension reads: `Snapshot/channels.json`, `Snapshot/state.json` and `Avatars/`.
enum SnapshotWriter {
    static func write(settings: AppSettings, items: InboxItems) {
        var topics = settings.topics
        for item in items.items where !topics.contains(item.topic) { topics.append(item.topic) }
        var channels: [String: ChannelInfo] = [:]
        for topic in topics { channels[topic] = .standard(topic: topic) }
        let channelSnapshot = ChannelsSnapshot(
            channels: channels, rules: settings.rules, origin: settings.ntfyOrigin, channelIconsOnAlerts: settings.channelIconsOnAlerts)
        if let data = try? JSONEncoder().encode(channelSnapshot) { try? SharedFiles.replace(data, name: "channels.json", in: "Snapshot") }
        let unread = items.items.filter { !$0.read }.map(\.id)
        let state = StateSnapshot(badge: unread.count, unread: unread)
        if let data = try? JSONEncoder().encode(state) { try? SharedFiles.replace(data, name: "state.json", in: "Snapshot") }
        for (topic, info) in channels where !SharedFiles.exists("\(topic).png", in: "Avatars") {
            if let png = AvatarRenderer.png(icon: info.icon, hue: info.hue) { try? SharedFiles.replace(png, name: "\(topic).png", in: "Avatars") }
        }
        if !SharedFiles.exists("default.png", in: "Avatars"), let png = AvatarRenderer.png(icon: ChannelInfo.defaultIcon, hue: 0) {
            try? SharedFiles.replace(png, name: "default.png", in: "Avatars")
        }
    }
}
