import Foundation

/// What the extension may change locally: a level is only ever lowered (PLAN 5.5 step 3).
public struct LocalAdjustment: Sendable, Equatable {
    public var level: AlertLevel
    public var silent: Bool
}

public enum LocalPolicy {
    /// `pushed` is the relay's level. A local mute, or a rule of `none`, makes the alert passive and silent; a lower level
    /// in the local rule table lowers it; nothing here ever raises it. A passive alert is always silent.
    public static func adjust(pushed: AlertLevel, topic: String, priority: Int, rules: RuleTable?, now: Int) -> LocalAdjustment {
        guard let rules else { return LocalAdjustment(level: pushed, silent: pushed == .passive) }
        if let mute = rules.topics[topic]?.muteUntil, mute > now { return LocalAdjustment(level: .passive, silent: true) }
        let entry = rules.entry(topic: topic, priority: priority)
        guard let cap = entry.level.alertLevel else { return LocalAdjustment(level: .passive, silent: true) }
        let level = min(pushed, cap)
        return LocalAdjustment(level: level, silent: level == .passive)
    }
}

/// The text of an alert. iOS shows the sender name (the channel) in place of the title and drops the pushed title
/// (device result P6), so the title is folded into the body.
public enum NotificationText {
    public static let moreAtHome = "More at home"

    public static func body(title: String?, message: String?, tags: [String]?, truncated: Bool) -> String {
        let emoji = EmojiTags.emojis(in: tags ?? [])
        let prefix = emoji.isEmpty ? "" : emoji.joined() + " "
        let title = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let message = message ?? ""
        var text: String
        if !title.isEmpty {
            text = prefix + title + (message.isEmpty ? "" : "\n" + message)
        } else {
            text = prefix + message
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if truncated { text += (text.isEmpty ? "" : "\n") + moreAtHome }
        return text
    }
}

/// ntfy shows tags that name an emoji in front of the title.
public enum EmojiTags {
    static let table: [String: String] = [
        "warning": "⚠️", "rotating_light": "🚨", "white_check_mark": "✅", "heavy_check_mark": "✔️", "x": "❌",
        "no_entry": "⛔", "skull": "💀", "fire": "🔥", "tada": "🎉", "partying_face": "🥳", "bell": "🔔", "loudspeaker": "📢",
        "mega": "📣", "tv": "📺", "movie_camera": "🎥", "clapper": "🎬", "cd": "💿", "floppy_disk": "💾", "computer": "💻",
        "desktop_computer": "🖥️", "package": "📦", "lock": "🔒", "unlock": "🔓", "key": "🔑", "shield": "🛡️", "mag": "🔍",
        "wrench": "🔧", "hammer": "🔨", "gear": "⚙️", "zap": "⚡", "battery": "🔋", "electric_plug": "🔌", "bulb": "💡",
        "thermometer": "🌡️", "snowflake": "❄️", "sunny": "☀️", "cloud": "☁️", "umbrella": "☔", "house": "🏠",
        "car": "🚗", "truck": "🚚", "email": "📧", "envelope": "✉️", "calendar": "📅", "clock": "🕐", "hourglass": "⌛",
        "chart_with_upwards_trend": "📈", "chart_with_downwards_trend": "📉", "bug": "🐛", "construction": "🚧",
        "stop_sign": "🛑", "red_circle": "🔴", "green_circle": "🟢", "large_blue_circle": "🔵", "yellow_circle": "🟡",
        "thumbsup": "👍", "+1": "👍", "thumbsdown": "👎", "-1": "👎", "eyes": "👀", "pray": "🙏", "100": "💯",
        "heart": "❤️", "star": "⭐", "sos": "🆘", "information_source": "ℹ️", "question": "❓", "exclamation": "❗",
        "arrow_up": "⬆️", "arrow_down": "⬇️", "repeat": "🔁", "recycle": "♻️", "trash": "🗑️", "cop": "👮",
        "dog": "🐶", "cat": "🐱", "robot": "🤖", "ghost": "👻", "poop": "💩", "sparkles": "✨", "boom": "💥",
    ]

    public static func emojis(in tags: [String]) -> [String] { tags.compactMap { table[$0] } }
}

/// The 12 named hues of a channel. A channel's hue is its index; for now it is derived from the topic.
public enum Hue {
    public static let count = 12

    public static func index(forTopic topic: String) -> Int {
        let digest = Hashing.sha256Hex("hue\n" + topic)
        return Int(digest.prefix(8), radix: 16).map { $0 % count } ?? 0
    }

    /// The 12 names, in hue order; the index is what is stored.
    public static let names = [
        "vermilion", "orange", "amber", "lime", "green", "teal", "cyan", "azure", "indigo", "violet", "magenta", "rose",
    ]

    public static func name(index: Int) -> String { names[((index % count) + count) % count] }

    /// nil for a name that is not one of the 12.
    public static func index(named name: String) -> Int? { names.firstIndex(of: name.lowercased()) }

    /// `#RRGGBB` of the tile colour.
    public static func hex(index: Int) -> String {
        let c = rgb(index: index)
        func byte(_ v: Double) -> Int { min(255, max(0, Int((v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }

    /// Solid tile colour at a fixed lightness, chosen so a white glyph on it meets 3:1.
    public static func rgb(index: Int) -> (r: Double, g: Double, b: Double) {
        hslToRGB(h: Double(((index % count) + count) % count) * 30 + 8, s: 0.58, l: 0.36)
    }

    static func hslToRGB(h: Double, s: Double, l: Double) -> (r: Double, g: Double, b: Double) {
        let c = (1 - abs(2 * l - 1)) * s
        let hp = h.truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r1, g1, b1): (Double, Double, Double) = switch Int(hp) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        let m = l - c / 2
        return (r1 + m, g1 + m, b1 + m)
    }

    /// WCAG contrast of white against the tile colour.
    public static func contrastWithWhite(index: Int) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let c = rgb(index: index)
        let lum = 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
        return 1.05 / (lum + 0.05)
    }
}

/// A button set (PLAN 5.6): category id `a.<12 hex>` over each button's kind, label and flags; button ids `<category>.0..2`.
public struct ActionCategory: Codable, Sendable, Equatable {
    public struct Button: Codable, Sendable, Equatable {
        public var id: String
        public var kind: String
        public var title: String
        public var clear: Bool
    }

    public var id: String
    public var buttons: [Button]

    public static let openCategoryId = "actions.open"
    public static let openButtonId = "actions.open.button"
    public static let maxButtons = 3

    /// nil when the message has no supported button.
    public init?(actions: [NtfyAction]?) {
        let usable = (actions ?? []).filter(\.isSupported).prefix(Self.maxButtons)
        guard !usable.isEmpty else { return nil }
        let material = usable
            .map { "\($0.action)\u{1F}\($0.label)\u{1F}\($0.clear == true ? "1" : "0")" }
            .joined(separator: "\u{1E}")
        let id = "a." + String(Hashing.sha256Hex(material).prefix(12))
        self.id = id
        buttons = usable.enumerated().map {
            Button(id: "\(id).\($0.offset)", kind: $0.element.action, title: $0.element.label, clear: $0.element.clear == true)
        }
    }
}
