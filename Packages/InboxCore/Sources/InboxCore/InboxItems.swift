import Foundation

/// One message as the list shows it.
public struct InboxItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String          // notification id
    public var eventId: String
    public var topic: String
    public var logicalId: String
    public var time: Int           // event time, Unix seconds
    public var title: String?
    public var message: String?
    public var priority: Int
    public var tags: [String]
    public var level: AlertLevel
    public var truncated: Bool
    public var actions: [NtfyAction]
    public var click: String?
    public var receivedAt: Int     // Unix milliseconds
    public var read: Bool
    /// The relay journal sequence the event came with (push or journal), when it had one.
    public var seq: Int?

    init(file: EventFile) {
        let e = file.event
        id = file.notificationId; eventId = e.e; topic = e.t; logicalId = e.l; time = e.ts
        title = e.ti; message = e.m; priority = e.p; tags = e.tg ?? []; level = e.lv; truncated = e.tr == true
        actions = e.ac ?? []; click = e.cl; receivedAt = file.at; read = false; seq = file.s
    }
}

/// The messages the app holds, newest revision per (topic, logical id). Pure rules; a store persists the value.
/// An older revision never replaces a newer one and never brings back a deleted message.
public struct InboxItems: Codable, Sendable, Equatable {
    public private(set) var items: [InboxItem] = []
    /// `topic\nlogicalId` -> event time of the delete.
    private var deleted: [String: Int] = [:]

    public init() {}

    private static func key(_ topic: String, _ logicalId: String) -> String { topic + "\n" + logicalId }

    /// Returns true when the list changed.
    @discardableResult
    public mutating func apply(_ file: EventFile) -> Bool {
        let e = file.event
        let key = Self.key(e.t, e.l)
        switch e.ev {
        case "delete":
            if let old = deleted[key], old >= e.ts { return false }
            deleted[key] = e.ts
            let before = items.count
            items.removeAll { Self.key($0.topic, $0.logicalId) == key && $0.time <= e.ts }
            return items.count != before
        case "clear":
            var changed = false
            for i in items.indices where Self.key(items[i].topic, items[i].logicalId) == key && !items[i].read {
                items[i].read = true
                changed = true
            }
            return changed
        default:
            if let gone = deleted[key], e.ts <= gone { return false }
            let incoming = InboxItem(file: file)
            if let i = items.firstIndex(where: { Self.key($0.topic, $0.logicalId) == key }) {
                if items[i].eventId == e.e || items[i].time > e.ts { return false }
                var next = incoming
                next.read = false
                items[i] = next
            } else {
                items.append(incoming)
            }
            deleted[key] = nil
            items.sort { ($0.time, $0.receivedAt) > ($1.time, $1.receivedAt) }
            return true
        }
    }

    public mutating func markRead(id: String) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].read = true }
    }

    public var unreadCount: Int { items.filter { !$0.read }.count }
}
