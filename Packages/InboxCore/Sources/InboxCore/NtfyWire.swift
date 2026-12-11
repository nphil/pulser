import Foundation

/// Decodes each field on its own: a field of the wrong type is treated as absent instead of failing the whole event.
extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { try? decodeIfPresent(type, forKey: key) }

    func lenientInt(_ key: Key) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: key), v.isFinite, abs(v) < 1e15 { return Int(v) }
        if let v = try? decodeIfPresent(String.self, forKey: key) { return Int(v) }
        return nil
    }
}

/// One ntfy action button (`view`, `http`, `copy`, `broadcast`), as published.
public struct NtfyAction: Codable, Sendable, Equatable {
    public var id: String?
    public var action: String
    public var label: String
    public var url: String?
    public var method: String?
    public var headers: [String: String]?
    public var body: String?
    public var clear: Bool?
    public var intent: String?
    public var extras: [String: String]?

    public init(
        id: String? = nil, action: String, label: String, url: String? = nil, method: String? = nil,
        headers: [String: String]? = nil, body: String? = nil, clear: Bool? = nil, intent: String? = nil,
        extras: [String: String]? = nil
    ) {
        self.id = id; self.action = action; self.label = label; self.url = url; self.method = method
        self.headers = headers; self.body = body; self.clear = clear; self.intent = intent; self.extras = extras
    }

    private enum CodingKeys: String, CodingKey { case id, action, label, url, method, headers, body, clear, intent, extras }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id)
        action = c.lenient(String.self, .action) ?? ""
        label = c.lenient(String.self, .label) ?? ""
        url = c.lenient(String.self, .url)
        method = c.lenient(String.self, .method)
        headers = c.lenient([String: String].self, .headers)
        body = c.lenient(String.self, .body)
        clear = c.lenient(Bool.self, .clear)
        intent = c.lenient(String.self, .intent)
        extras = c.lenient([String: String].self, .extras)
    }

    /// Buttons the app offers: `broadcast` exists only on Android.
    public var isSupported: Bool { ["view", "http", "copy"].contains(action) && !label.isEmpty }
}

public struct NtfyAttachment: Codable, Sendable, Equatable {
    public var name: String?
    public var type: String?
    public var size: Int?
    public var expires: Int?
    public var url: String?

    public init(name: String? = nil, type: String? = nil, size: Int? = nil, expires: Int? = nil, url: String? = nil) {
        self.name = name; self.type = type; self.size = size; self.expires = expires; self.url = url
    }

    private enum CodingKeys: String, CodingKey { case name, type, size, expires, url }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenient(String.self, .name)
        type = c.lenient(String.self, .type)
        size = c.lenientInt(.size)
        expires = c.lenientInt(.expires).flatMap { $0 > 0 ? $0 : nil }
        url = c.lenient(String.self, .url)
    }
}

/// An event from ntfy's JSON stream or poll (`docs/research/ntfy-ios.md`). Unknown fields are ignored.
public struct NtfyEvent: Codable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case message, delete, clear, open, keepalive, pollRequest, other(String)
    }

    public var id: String
    public var time: Int
    public var expires: Int?
    public var event: String
    public var topic: String
    public var sequenceId: String?
    public var title: String?
    public var message: String?
    public var priority: Int?
    public var tags: [String]?
    public var click: String?
    public var icon: String?
    public var contentType: String?
    public var actions: [NtfyAction]?
    public var attachment: NtfyAttachment?

    public init(
        id: String, time: Int, expires: Int? = nil, event: String = "message", topic: String, sequenceId: String? = nil,
        title: String? = nil, message: String? = nil, priority: Int? = nil, tags: [String]? = nil, click: String? = nil,
        icon: String? = nil, contentType: String? = nil, actions: [NtfyAction]? = nil, attachment: NtfyAttachment? = nil
    ) {
        self.id = id; self.time = time; self.expires = expires; self.event = event; self.topic = topic
        self.sequenceId = sequenceId; self.title = title; self.message = message; self.priority = priority
        self.tags = tags; self.click = click; self.icon = icon; self.contentType = contentType
        self.actions = actions; self.attachment = attachment
    }

    private enum CodingKeys: String, CodingKey {
        case id, time, expires, event, topic, title, message, priority, tags, click, icon, actions, attachment
        case sequenceId = "sequence_id"
        case contentType = "content_type"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id) ?? ""
        time = c.lenientInt(.time) ?? 0
        expires = c.lenientInt(.expires)
        event = c.lenient(String.self, .event) ?? "message"
        topic = c.lenient(String.self, .topic) ?? ""
        sequenceId = c.lenient(String.self, .sequenceId)
        title = c.lenient(String.self, .title)
        message = c.lenient(String.self, .message)
        priority = c.lenientInt(.priority)
        tags = c.lenient([String].self, .tags)
        click = c.lenient(String.self, .click)
        icon = c.lenient(String.self, .icon)
        contentType = c.lenient(String.self, .contentType)
        actions = c.lenient([NtfyAction].self, .actions)
        attachment = c.lenient(NtfyAttachment.self, .attachment)
    }

    public var kind: Kind {
        switch event {
        case "message": .message
        case "message_delete": .delete
        case "message_clear": .clear
        case "open": .open
        case "keepalive": .keepalive
        case "poll_request": .pollRequest
        default: .other(event)
        }
    }

    public var logicalId: String { Identifiers.logicalId(id: id, sequenceId: sequenceId) }

    /// One line of ntfy's stream; nil for anything that is not an event with an id.
    public static func parse(line: Data) -> NtfyEvent? {
        guard let event = try? JSONDecoder().decode(NtfyEvent.self, from: line), !event.id.isEmpty else { return nil }
        return event
    }
}
