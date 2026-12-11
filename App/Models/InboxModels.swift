import Foundation
import InboxCore
import InboxStore
import SwiftUI

/// What one card shows, built off the main thread so a row's body does no work (PLAN section 7). Equatable, so a row whose
/// model did not change is not redrawn.
struct CardModel: Identifiable, Equatable, Sendable {
    struct Button: Equatable, Sendable {
        enum Kind: Sendable { case view, copy }
        let label: String
        let kind: Kind
        /// The address to open, or the text to copy.
        let value: String
    }

    struct File: Equatable, Sendable {
        let name: String
        let kind: AttachmentKind
        let state: AttachmentState
        let size: String?
        let path: String?
        let error: String?
    }

    let id: Int64
    let channelId: Int64
    let topic: String
    let channelName: String
    let icon: ChannelIcon
    let hue: Int
    let title: String?
    let body: String?
    let time: Int
    let read: Bool
    let badge: PriorityBadge?
    let file: File?
    let buttons: [Button]
    let stacked: Bool
    /// On the first card of a collapsed bundle: the "5 more from Media" line inside the card.
    let more: MoreModel?
    let accessibility: String
}

struct MoreModel: Identifiable, Equatable, Sendable {
    let id: Int64
    let count: Int
    let expanded: Bool
    let channelName: String
}

enum InboxItem: Identifiable, Equatable, Sendable {
    case card(CardModel)
    case more(MoreModel)

    var id: String {
        switch self {
        case .card(let card): "c\(card.id)"
        case .more(let more): "m\(more.id)"
        }
    }
}

struct InboxDay: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let count: Int
    let items: [InboxItem]
}

/// The time of a card in words: "now", "5 min", "2 h", then the clock, "Yesterday", the weekday or the date.
enum RelativeText {
    static func string(time: Int, now: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(time))
        switch RelativeTime.bucket(time: time, now: now, calendar: .current) {
        case .now: return "now"
        case .minutes(let n): return "\(n) min"
        case .hours(let n): return "\(n) h"
        case .clock: return date.formatted(date: .omitted, time: .shortened)
        case .yesterday: return "Yesterday"
        case .weekday: return date.formatted(.dateTime.weekday(.abbreviated))
        case .date: return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }
}

extension AttachmentKind {
    var symbol: String {
        switch self {
        case .image, .gif: "photo"
        case .video: "play.rectangle"
        case .audio: "waveform"
        case .pdf: "doc.richtext"
        case .text: "doc.text"
        case .document: "doc"
        case .archive: "archivebox"
        case .other: "paperclip"
        }
    }

    /// A kind that is drawn as a picture on the card once downloaded.
    var hasThumbnail: Bool { self == .image || self == .gif || self == .video }
}

enum InboxModels {
    /// Lays out `rows` (newest first) into days, cards and bundles. Pure apart from reading the actions of rows that have any.
    nonisolated static func days(rows: [MessageRow], store: InboxStore, open: Set<Int64>, bundling: Bool, now: Int) -> [InboxDay] {
        let layout = InboxLayout.days(
            times: rows.map(\.time), channels: rows.map(\.channelId), ids: rows.map(\.id), open: open, now: now,
            calendar: .current, bundling: bundling)
        return layout.map { day in
            var items: [InboxItem] = []
            var skip = false
            for (position, entry) in day.entries.enumerated() {
                if skip { skip = false; continue }
                switch entry {
                case .card(let index, let stacked):
                    var more: MoreModel?
                    if stacked, position + 1 < day.entries.count, case .more(let anchor, let count, false) = day.entries[position + 1], anchor == index {
                        more = MoreModel(id: rows[anchor].id, count: count, expanded: false, channelName: rows[anchor].channelName)
                        skip = true
                    }
                    items.append(.card(card(rows[index], store: store, stacked: stacked, more: more, now: now)))
                case .more(let anchor, let count, let expanded):
                    items.append(.more(MoreModel(id: rows[anchor].id, count: count, expanded: expanded, channelName: rows[anchor].channelName)))
                }
            }
            return InboxDay(id: day.section.dayStart, title: title(day.section.label), count: day.section.range.count, items: items)
        }
    }

    nonisolated static func title(_ label: DayLabel) -> String {
        switch label {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .date(let start): Date(timeIntervalSince1970: TimeInterval(start)).formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    nonisolated static func card(_ row: MessageRow, store: InboxStore, stacked: Bool, more: MoreModel? = nil, now: Int) -> CardModel {
        var buttons: [CardModel.Button] = []
        if row.hasActions, let detail = try? store.message(id: row.id) {
            for action in detail.actions where action.isSupported {
                switch action.action {
                case "view": if let url = action.url { buttons.append(.init(label: action.label, kind: .view, value: url)) }
                case "copy": buttons.append(.init(label: action.label, kind: .copy, value: action.url ?? action.label))
                default: break
                }
            }
        }
        let badge = PriorityBadge(priority: Priority.normalised(row.priority))
        let file = row.attachment.map {
            CardModel.File(
                name: $0.displayName, kind: $0.kind, state: $0.state, size: ($0.bytes ?? $0.size).map(SizeText.format), path: $0.path,
                error: $0.error)
        }
        let heading = row.title.flatMap { $0.isEmpty ? nil : $0 } ?? row.body?.split(separator: "\n").first.map(String.init) ?? ""
        var parts = [row.channelName]
        if let badge { parts.append(badge.label.lowercased()) }
        parts.append(heading)
        if row.title.map({ !$0.isEmpty }) == true, let text = row.body, !text.isEmpty { parts.append(text) }
        parts.append(RelativeText.string(time: row.time, now: now))
        if !row.read { parts.append("unread") }
        if !buttons.isEmpty { parts.append(buttons.count == 1 ? "1 action" : "\(buttons.count) actions") }
        if let file { parts.append("file \(file.name)") }
        if let more { parts.append("\(more.count) more from \(more.channelName)") }
        return CardModel(
            id: row.id, channelId: row.channelId, topic: row.topic, channelName: row.channelName,
            icon: ChannelIcon(raw: row.channelIcon, topic: row.topic), hue: row.hue, title: row.title.flatMap { $0.isEmpty ? nil : $0 },
            body: row.body.flatMap { $0.isEmpty ? nil : $0 }, time: row.time, read: row.read, badge: badge, file: file,
            buttons: buttons, stacked: stacked, more: more, accessibility: parts.joined(separator: ", "))
    }
}
