import Foundation

/// Files of the App Group protocol (PLAN 5.3) and their contents.

public struct ChannelInfo: Codable, Sendable, Equatable {
    public var name: String
    /// `symbol:<name>`, `emoji:<char>` or `image:<file>`.
    public var icon: String
    public var hue: Int
    public var showIconOnAlerts: Bool

    public init(name: String, icon: String, hue: Int, showIconOnAlerts: Bool = true) {
        self.name = name; self.icon = icon; self.hue = hue; self.showIconOnAlerts = showIconOnAlerts
    }

    public static let defaultIcon = "symbol:bell.fill"

    /// What a channel looks like before Nitin customises it: a friendly name, an icon and hue from the topic (`ChannelDefaults`).
    public static func standard(topic: String) -> ChannelInfo {
        let look = ChannelDefaults.look(topic: topic)
        return ChannelInfo(name: look.name, icon: "symbol:" + look.symbol, hue: look.hue)
    }
}

/// `Snapshot/channels.json`: written by the app only, read by the extension.
public struct ChannelsSnapshot: Codable, Sendable, Equatable {
    public var v: Int
    public var channelIconsOnAlerts: Bool
    /// The ntfy origin the notification ids are scoped to.
    public var origin: String?
    public var channels: [String: ChannelInfo]
    public var rules: RuleTable?

    public init(channels: [String: ChannelInfo], rules: RuleTable?, origin: String?, channelIconsOnAlerts: Bool = true) {
        self.v = 1; self.channels = channels; self.rules = rules; self.origin = origin
        self.channelIconsOnAlerts = channelIconsOnAlerts
    }

    public func channel(for topic: String) -> ChannelInfo { channels[topic] ?? .standard(topic: topic) }
}

/// `Snapshot/state.json`: written by the app only. The extension's badge estimate starts from it.
public struct StateSnapshot: Codable, Sendable, Equatable {
    public var v: Int
    public var badge: Int
    /// Notification ids of the unread items the badge counts.
    public var unread: [String]

    public init(badge: Int, unread: [String]) {
        self.v = 1; self.badge = badge; self.unread = unread
    }
}

/// `Events/<event id>.json`: one per push the extension opened, written once, deleted by the app after it has stored it.
public struct EventFile: Codable, Sendable, Equatable {
    public var v: Int
    /// Relay sequence number of the push.
    public var s: Int?
    public var notificationId: String
    public var threadId: String
    /// When the extension handled it, Unix milliseconds.
    public var at: Int
    public var via: String
    public var event: SealedEvent

    public init(s: Int?, notificationId: String, threadId: String, at: Int, via: String = "push", event: SealedEvent) {
        self.v = 1; self.s = s; self.notificationId = notificationId; self.threadId = threadId; self.at = at
        self.via = via; self.event = event
    }
}

/// `Receipts/<uuid>.json`: one item of `POST /devices/{id}/receipts`.
public struct ReceiptFile: Codable, Sendable, Equatable {
    public var s: Int
    public var e: String
    public var at: Int
    public var via: String

    public init(s: Int, e: String, at: Int, via: String = "push") {
        self.s = s; self.e = e; self.at = at; self.via = via
    }
}

/// `Categories/<id>.json` is an `ActionCategory`.

public enum Topics {
    public static let maximum = 150

    public static func isValid(_ topic: String) -> Bool {
        guard (1...64).contains(topic.utf8.count) else { return false }
        return topic.utf8.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F || b == 0x2D
        }
    }

    /// Topics typed by hand, separated by spaces, commas or lines: valid ones only, no duplicates, first 150.
    public static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for part in text.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
            let topic = String(part)
            if isValid(topic), seen.insert(topic).inserted, out.count < maximum { out.append(topic) }
        }
        return out
    }
}
