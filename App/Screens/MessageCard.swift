import InboxCore
import InboxStore
import SwiftUI

/// The time of a card, kept alive by the single minute ticker. Only this small view observes it.
struct RelativeTimeText: View {
    let time: Int
    private let ticker = MinuteTicker.shared

    var body: some View {
        Text(RelativeText.string(time: time, now: Int(ticker.now.timeIntervalSince1970)))
    }
}

/// One message in the inbox or a channel. Equatable on its model, so a list that changes elsewhere does not redraw it.
struct MessageCard: View, Equatable {
    let model: CardModel
    var showsChannel = true
    let open: () -> Void
    let run: (CardModel.Button) -> Void
    let toggleMore: (Int64) -> Void

    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = Size.tile

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.model == rhs.model && lhs.showsChannel == rhs.showsChannel }

    var body: some View {
        let card = VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.s3) {
                IconTile(icon: model.icon, hue: model.hue, size: tile, unreadDot: !model.read)
                VStack(alignment: .leading, spacing: 2) {
                    meta
                    if let title = model.title {
                        Text(title)
                            .font(.callout.weight(model.read ? .medium : .semibold))
                            .foregroundStyle(model.read ? theme.ink2 : theme.ink)
                    }
                    if let body = model.body {
                        Text(body).font(.subheadline).foregroundStyle(theme.ink2).lineLimit(3).padding(.top, 2)
                    }
                    if let file = model.file { FileStrip(file: file).padding(.top, Space.s3) }
                    if !model.buttons.isEmpty { buttons.padding(.top, Space.s3) }
                }
            }
            if let more = model.more { moreLine(more) }
        }
        .padding(Space.s3 + 2)
        .cardSurface(tint: theme.tint(model.hue), lit: !model.read)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)

        card
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.accessibility)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
            .accessibilityActions {
                ForEach(Array(model.buttons.enumerated()), id: \.offset) { _, button in
                    Button(button.label) { run(button) }
                }
            }
            .accessibilityIdentifier("inbox.row")
    }

    private var meta: some View {
        HStack(spacing: 6) {
            if showsChannel {
                Text(model.channelName).font(.footnote.weight(.semibold)).foregroundStyle(theme.ink2).lineLimit(1)
            }
            if showsChannel { Text("·").font(.footnote).foregroundStyle(theme.ink3).accessibilityHidden(true) }
            RelativeTimeText(time: model.time).font(.footnote).foregroundStyle(theme.ink2).lineLimit(1)
            Spacer(minLength: 0)
            if let badge = model.badge { PriorityPill(badge: badge) }
        }
        .frame(minHeight: 20)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s2) { buttonViews }
            VStack(alignment: .leading, spacing: Space.s2) { buttonViews }
        }
    }

    @ViewBuilder
    private var buttonViews: some View {
        ForEach(Array(model.buttons.enumerated()), id: \.offset) { index, button in
            Button { run(button) } label: {
                Label(button.label, systemImage: button.kind == .copy ? "doc.on.doc" : "arrow.up.right")
                    .labelStyle(.titleOnly)
            }
            .buttonStyle(ActionButtonStyle(primary: index == 0))
        }
    }

    private func moreLine(_ more: MoreModel) -> some View {
        Button { toggleMore(more.id) } label: {
            HStack {
                (Text("\(more.count) more from ") + Text(more.channelName).fontWeight(.semibold))
                    .font(.footnote).foregroundStyle(theme.ink2)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(theme.ink3)
            }
            .frame(minHeight: 36)
            .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, Space.s2)
        .accessibilityIdentifier("inbox.more.\(more.id)")
    }
}

/// The "Show fewer" line under an open bundle.
struct ShowFewerRow: View {
    let more: MoreModel
    let toggle: (Int64) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button { toggle(more.id) } label: {
            HStack(spacing: Space.s2) {
                Text("Show fewer").font(.footnote.weight(.semibold))
                Image(systemName: "chevron.up").font(.footnote.weight(.semibold))
            }
            .foregroundStyle(theme.ink2)
            .frame(maxWidth: .infinity, minHeight: Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("inbox.fewer")
    }
}

/// A card's file: the picture itself for an image or video that is on the phone, a chip for everything else.
struct FileStrip: View {
    let file: CardModel.File
    @Environment(\.theme) private var theme

    var body: some View {
        if file.kind.hasThumbnail, file.state == .ready, let path = file.path {
            PictureView(url: AppFiles.fileURL(path), maxPixel: 480, video: file.kind == .video)
                .frame(maxWidth: .infinity)
                .frame(height: Size.thumb)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(alignment: .center) {
                    if file.kind == .video {
                        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).padding(14)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }
                .accessibilityIdentifier("card.thumb")
        } else {
            HStack(spacing: Space.s2) {
                Image(systemName: file.kind.symbol).foregroundStyle(theme.ink2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(file.name).font(.footnote.weight(.semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(stateText).font(.caption).foregroundStyle(theme.ink2)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s3)
            .wellSurface(radius: Radius.control)
            .accessibilityIdentifier("card.file")
        }
    }

    private var stateText: String {
        switch file.state {
        case .ready: file.size ?? "On this phone"
        case .downloading: "Downloading…"
        case .waitingForHome: "Waiting for home"
        case .notDownloaded: [file.size, "Tap to download"].compactMap { $0 }.joined(separator: " · ")
        case .expired: "No longer on the server"
        case .failed: "Download failed"
        }
    }
}
