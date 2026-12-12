import Foundation

/// What a channel looks like before the user customises it: a friendly name, an SF Symbol and a hue, chosen from the topic's name
/// (and the ntfy tags of its messages). Pure: the store applies it when a channel is created, the extension when a topic is unknown.
public enum ChannelDefaults {
    public struct Look: Sendable, Equatable {
        public let name: String
        /// An SF Symbol name.
        public let symbol: String
        public let hue: Int
    }

    /// Topics Nitin's setup uses, by exact name.
    static let known: [String: Look] = [
        "beastnas-server": Look(name: "BeastNAS", symbol: "server.rack", hue: 7),
        "beastnas-media": Look(name: "Media", symbol: "play.rectangle", hue: 9),
        "beastnas-home": Look(name: "Home", symbol: "house", hue: 2),
        "beastnas-backup-ok": Look(name: "Backups", symbol: "archivebox", hue: 4),
        "homelabber": Look(name: "HomeLabber", symbol: "square.stack.3d.up", hue: 8),
        "cody-alerts": Look(name: "Cody", symbol: "chevron.left.forwardslash.chevron.right", hue: 1),
        "nitin-share": Look(name: "My devices", symbol: "iphone.and.arrow.forward", hue: 5),
        "pulser-test": Look(name: "Pulser test", symbol: "checkmark.seal", hue: 3),
    ]

    /// Keywords to symbols, first match wins. A keyword of four letters or more matches inside a word; a shorter one only as a word.
    static let keywords: [(words: [String], symbol: String)] = [
        (["backup", "snapshot", "restic", "borg"], "archivebox"),
        (["disk", "drive", "storage", "smart", "raid", "zfs", "array"], "internaldrive"),
        (["download", "torrent", "sonarr", "radarr"], "arrow.down.circle"),
        (["upload", "sync"], "arrow.up.circle"),
        (["alert", "alarm", "warning", "error", "critical", "fail", "danger", "skull", "rotating_light"], "exclamationmark.triangle"),
        (["media", "movie", "plex", "jellyfin", "video", "film"], "play.rectangle"),
        (["music", "audio", "podcast"], "music.note"),
        (["camera", "doorbell", "motion"], "video"),
        (["home", "house", "door", "light", "thermostat", "temperature"], "house"),
        (["security", "login", "ssh", "firewall", "lock", "auth"], "lock.shield"),
        (["network", "wifi", "router", "dns", "vpn", "tailscale"], "network"),
        (["server", "nas", "host", "docker", "container", "cpu", "memory"], "server.rack"),
        (["update", "upgrade", "release", "version"], "arrow.triangle.2.circlepath"),
        (["build", "deploy", "git", "commit", "pipeline"], "hammer"),
        (["battery", "power", "ups", "energy", "electric"], "bolt"),
        (["weather", "rain", "snow", "storm"], "cloud.rain"),
        (["mail", "email", "inbox"], "envelope"),
        (["calendar", "reminder", "todo", "task"], "checklist"),
        (["test"], "checkmark.seal"),
        (["success", "done", "complete", "finished", "heavy_check_mark", "white_check_mark"], "checkmark.circle"),
    ]

    public static let fallbackSymbol = "bell.fill"

    /// "my-topic_name" as "My Topic Name".
    public static func friendlyName(topic: String) -> String {
        let words = topic.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." || $0 == " " })
        let text = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return text.isEmpty ? topic : text
    }

    /// The name shown for a channel the user has not renamed.
    public static func name(topic: String) -> String { known[topic]?.name ?? friendlyName(topic: topic) }

    /// The symbol a topic's own words (and tags) point at, or the bell.
    public static func symbol(topic: String, tags: [String] = []) -> String {
        for source in [tags, [topic]] {
            let words = source.flatMap { $0.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }).map(String.init) }
            for entry in keywords {
                for keyword in entry.words where words.contains(where: { $0 == keyword || (keyword.count >= 4 && $0.contains(keyword)) }) {
                    return entry.symbol
                }
            }
        }
        return fallbackSymbol
    }

    public static func look(topic: String, tags: [String] = []) -> Look {
        if let look = known[topic] { return look }
        return Look(name: friendlyName(topic: topic), symbol: symbol(topic: topic, tags: tags), hue: Hue.index(forTopic: topic))
    }

    public static func icon(topic: String, tags: [String] = []) -> String { "symbol:" + look(topic: topic, tags: tags).symbol }
}

/// Words of a message as a list or an alert shows them.
public enum MessageText {
    /// Text without leading "..." or "…" left by a truncated source, trimmed.
    public static func clean(_ text: String) -> String {
        var s = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        while true {
            if s.hasPrefix("...") { s = s.dropFirst(3) } else if s.hasPrefix("…") { s = s.dropFirst() } else { break }
            s = s.drop(while: { $0.isWhitespace })
        }
        return String(s)
    }

    /// One line for a preview: Markdown block marks removed from each line, lines and runs of whitespace joined by single spaces.
    public static func preview(_ text: String) -> String {
        let lines = clean(text).split(whereSeparator: \.isNewline).map { line -> String in
            var s = Substring(line.trimmingCharacters(in: .whitespaces))
            if let r = s.range(of: #"^(#{1,6}\s+|[-*+]\s+|>\s*)"#, options: .regularExpression) { s = s[r.upperBound...] }
            return String(s)
        }
        return lines.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// `preview` with inline Markdown marks removed too, for places that draw plain text.
    public static func plainPreview(_ text: String) -> String {
        var s = preview(text)
        let rules: [(String, String)] = [
            (#"\[([^\]]+)\]\([^)]*\)"#, "$1"), (#"\*\*(.+?)\*\*"#, "$1"), (#"__(.+?)__"#, "$1"),
            (#"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])"#, "$1"), (#"`([^`]+)`"#, "$1"), (#"~~(.+?)~~"#, "$1"),
        ]
        for (pattern, template) in rules {
            s = s.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return s
    }

    private static let autoFilePrefix = "You received a file: "

    /// ntfy's own body for an upload with no text ("You received a file: name"): the file name, else nil.
    public static func autoFileName(_ body: String?) -> String? {
        guard let body, body.hasPrefix(autoFilePrefix), !body.contains("\n") else { return nil }
        return String(body.dropFirst(autoFilePrefix.count))
    }

    /// The body to show next to a message's file: nil when it is only ntfy's automatic line.
    public static func body(_ body: String?, hasFile: Bool) -> String? {
        guard let body, !body.isEmpty else { return nil }
        if hasFile, autoFileName(body) != nil { return nil }
        return body
    }
}
