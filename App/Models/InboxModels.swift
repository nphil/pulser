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
    /// The body with Markdown applied, whitespace collapsed (a preview).
    let body: AttributedString?
    /// The same text without marks, for copying and for the spoken label.
    let plainBody: String?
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

    /// Inline Markdown (bold, italics, code, links) of one line; the plain text when it does not parse.
    nonisolated static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnly))) ?? AttributedString(text)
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
        let shownBody = MessageText.body(row.body, hasFile: row.attachment != nil)
        let plain = shownBody.map(MessageText.plainPreview).flatMap { $0.isEmpty ? nil : $0 }
        let heading = row.title.flatMap { $0.isEmpty ? nil : $0 } ?? plain ?? ""
        var parts = [row.channelName]
        if let badge { parts.append(badge.label.lowercased()) }
        parts.append(heading)
        if row.title.map({ !$0.isEmpty }) == true, let plain { parts.append(plain) }
        parts.append(RelativeText.string(time: row.time, now: now))
        if !row.read { parts.append("unread") }
        if !buttons.isEmpty { parts.append(buttons.count == 1 ? "1 action" : "\(buttons.count) actions") }
        if let file { parts.append("file \(file.name)") }
        if let more { parts.append("\(more.count) more from \(more.channelName)") }
        return CardModel(
            id: row.id, channelId: row.channelId, topic: row.topic, channelName: row.channelName,
            icon: ChannelIcon(raw: row.channelIcon, topic: row.topic), hue: row.hue, title: row.title.flatMap { $0.isEmpty ? nil : $0 },
            body: shownBody.map(MessageText.preview).flatMap { $0.isEmpty ? nil : $0 }.map(Self.inline), plainBody: plain, time: row.time, read: row.read, badge: badge, file: file,
            buttons: buttons, stacked: stacked, more: more, accessibility: parts.joined(separator: ", "))
    }
}

/// What the Channels screen draws, split into pinned tiles and list rows and built off the main thread. Equatable, so a tile or
/// row whose model did not change is not redrawn, and a layout equal to the last one is not even published.
struct ChannelsLayout: Equatable, Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        let id: Int64
        let topic: String
        let name: String
        let icon: ChannelIcon
        let hue: Int
        let pinned: Bool
        let unread: Int
        let muted: Bool
        let lastText: String?
        let lastTime: Int?
    }

    let pinned: [Entry]
    let others: [Entry]
    /// "7 channels · 2 muted", the calm line under the title.
    let summary: String

    init(channels: [ChannelSummary]) {
        let now = InboxStore.now()
        var pinned: [Entry] = [], others: [Entry] = []
        for summary in channels where summary.channel.subscribed {
            let channel = summary.channel
            let entry = Entry(
                id: channel.id, topic: channel.topic, name: channel.displayName,
                icon: ChannelIcon(raw: channel.icon, topic: channel.topic), hue: channel.hue, pinned: channel.pinned,
                unread: summary.unread, muted: (channel.muteUntil ?? 0) > now,
                lastText: Self.lastText(summary), lastTime: summary.lastTime)
            if channel.pinned { pinned.append(entry) } else { others.append(entry) }
        }
        self.pinned = pinned
        self.others = others
        let all = pinned + others, muted = all.count { $0.muted }
        summary = all.isEmpty ? "" : "\(all.count) \(all.count == 1 ? "channel" : "channels")" + (muted > 0 ? " · \(muted) muted" : "")
    }

    var isEmpty: Bool { pinned.isEmpty && others.isEmpty }

    /// A last-message line without Markdown marks; ntfy's automatic "You received a file" line shows just the file name.
    private static func lastText(_ summary: ChannelSummary) -> String? {
        if let title = summary.lastTitle, !title.isEmpty { return MessageText.plainPreview(title) }
        guard let body = summary.lastBody else { return nil }
        let text = MessageText.autoFileName(body) ?? MessageText.plainPreview(body)
        return text.isEmpty ? nil : text
    }
}

// MARK: picture prefetch

extension ChannelIcon {
    /// The picture a tile of `size` points shows, as the decode request that fills the cache before the tile scrolls in.
    func prefetchRequest(size: CGFloat) -> ImageCache.Request? {
        pictureURL.map { ImageCache.Request(url: $0, maxPixel: Int(size * 3)) }
    }
}

extension Sequence where Element == InboxDay {
    /// The pictures of the first `limit` cards in reading order: channel pictures at tile size, thumbnails at card size.
    func prefetchRequests(limit: Int = 60) -> [ImageCache.Request] {
        var out: [ImageCache.Request] = []
        var seen = 0
        for day in self {
            for case .card(let card) in day.items {
                seen += 1
                if seen > limit { return out }
                if let request = card.icon.prefetchRequest(size: Size.tile) { out.append(request) }
                if let file = card.file, file.kind.hasThumbnail, file.state == .ready, let path = file.path {
                    out.append(.cardThumb(url: AppFiles.fileURL(path), video: file.kind == .video))
                }
            }
        }
        return out
    }
}

extension ChannelsLayout {
    func prefetchRequests() -> [ImageCache.Request] {
        (pinned + others).compactMap { $0.icon.prefetchRequest(size: Size.tile) }
    }
}

/// The width a card's thumbnail is drawn at, set once at launch from the screen (the card's width less its inset, padding and tile).
enum ThumbMetrics {
    nonisolated(unsafe) static var width: CGFloat = 281

    @MainActor static func configure(screenWidth: CGFloat) {
        width = max(160, (screenWidth - 2 * Space.inset - 2 * (Space.s3 + 2) - Size.tile - Space.s3).rounded())
    }
}

extension ImageCache.Request {
    /// A card's thumbnail: cropped to fill the card's picture slot, corners rounded, decoded off the main thread.
    nonisolated static func cardThumb(url: URL, video: Bool) -> ImageCache.Request {
        ImageCache.Request(
            url: url, maxPixel: Int(ThumbMetrics.width * 3), video: video, frame: CGSize(width: ThumbMetrics.width, height: Size.thumb),
            radius: Radius.control)
    }
}
