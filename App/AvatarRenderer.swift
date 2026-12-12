import InboxCore
import InboxStore
import os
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

    /// Draws the alert picture again after the symbol or colour changed. A chosen picture is left alone.
    static func refresh(topic: String, icon: String, hue: Int) {
        guard !icon.hasPrefix("image:"), let data = png(icon: icon, hue: hue) else { return }
        try? SharedFiles.replace(data, name: "\(topic).png", in: "Avatars")
    }

    /// A chosen picture scaled to fill 256 px, opaque, centred.
    static func pictureData(_ image: UIImage) -> Data? {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = max(size.width / image.size.width, size.height / image.size.height)
        let w = image.size.width * fill, h = image.size.height * fill
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }.pngData()
    }
}

/// Writes what the extension reads: `Snapshot/channels.json`, `Snapshot/state.json` and `Avatars/`.
enum SnapshotWriter {
    private static let drawnLooks = OSAllocatedUnfairLock(initialState: [String: String]())

    static func write(settings: AppSettings, channels records: [ChannelRecord], rules: RuleTable, unread: [String], badge: Int) {
        var channels: [String: ChannelInfo] = [:]
        for record in records { channels[record.topic] = record.info }
        let channelSnapshot = ChannelsSnapshot(
            channels: channels, rules: rules, origin: settings.ntfyOrigin, channelIconsOnAlerts: settings.channelIconsOnAlerts)
        if let data = try? JSONEncoder().encode(channelSnapshot) { try? SharedFiles.replace(data, name: "channels.json", in: "Snapshot") }
        let state = StateSnapshot(badge: badge, unread: unread)
        if let data = try? JSONEncoder().encode(state) { try? SharedFiles.replace(data, name: "state.json", in: "Snapshot") }
        // Alert pictures follow the channel's icon and colour, including the friendly defaults: drawn again when the look changed since
        // this launch drew it (or the file is missing). A chosen picture is the user's file and is never replaced.
        for (topic, info) in channels where !info.icon.hasPrefix("image:") {
            let signature = "\(info.icon)|\(info.hue)"
            let drawn = drawnLooks.withLock { $0[topic] == signature }
            if drawn, SharedFiles.exists("\(topic).png", in: "Avatars") { continue }
            if let png = AvatarRenderer.png(icon: info.icon, hue: info.hue) {
                try? SharedFiles.replace(png, name: "\(topic).png", in: "Avatars")
                drawnLooks.withLock { $0[topic] = signature }
            }
        }
        if !SharedFiles.exists("default.png", in: "Avatars"), let png = AvatarRenderer.png(icon: ChannelInfo.defaultIcon, hue: 0) {
            try? SharedFiles.replace(png, name: "default.png", in: "Avatars")
        }
    }
}
