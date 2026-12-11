import InboxCore
import InboxStore
import SwiftUI

struct ChannelRoute: Hashable, Identifiable {
    let id: Int64
}

/// The channels the phone follows: pinned ones as tiles, the rest in a group card.
struct ChannelsScreen: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    @State private var adding = false
    @State private var customising: ChannelRoute?
    @State private var path: [ChannelRoute] = []

    private var followed: [ChannelSummary] { model.channels.filter { $0.channel.subscribed } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if followed.isEmpty {
                    EmptyState(
                        title: "No channels yet", message: "Follow a channel to get its alerts here.", systemImage: "square.grid.2x2",
                        action: .init(title: "Add a channel", systemImage: "plus") { adding = true }, identifier: "channels.empty")
                } else {
                    VStack(alignment: .leading, spacing: Space.s3) {
                        let pinned = followed.filter { $0.channel.pinned }
                        let others = followed.filter { !$0.channel.pinned }
                        if !pinned.isEmpty {
                            SectionLabel(title: "Pinned")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Space.s3)], spacing: Space.s3) {
                                ForEach(pinned) { summary in
                                    NavigationLink(value: ChannelRoute(id: summary.id)) { PinnedTile(summary: summary) }
                                        .buttonStyle(.plain)
                                        .contextMenu { menu(summary) }
                                }
                            }
                        }
                        if !others.isEmpty {
                            SectionLabel(title: pinned.isEmpty ? "Channels" : "All channels", trailing: "\(others.count)")
                                .padding(.top, pinned.isEmpty ? 0 : Space.s2)
                            GroupCard {
                                ForEach(Array(others.enumerated()), id: \.element.id) { index, summary in
                                    if index > 0 { RowRule() }
                                    NavigationLink(value: ChannelRoute(id: summary.id)) { ChannelRow(summary: summary) }
                                        .buttonStyle(.plain)
                                        .contextMenu { menu(summary) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.bottom, Space.s5)
                }
            }
            .themedBackdrop()
            .scrollTelemetry("Channels")
            .navigationTitle("Channels")
            .navigationSubtitle("\(followed.count) followed")
            .navigationDestination(for: ChannelRoute.self) { ChannelScreen(model: model, id: $0.id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus").accessibilityLabel("Add channel") }
                        .accessibilityIdentifier("channels.add")
                }
            }
            .sheet(isPresented: $adding) { AddChannelSheet(model: model).themedSheet() }
            .sheet(item: $customising) { route in CustomiseSheet(model: model, id: route.id).themedSheet() }
        }
    }

    @ViewBuilder
    private func menu(_ summary: ChannelSummary) -> some View {
        Button(summary.channel.pinned ? "Unpin" : "Pin", systemImage: summary.channel.pinned ? "pin.slash" : "pin") {
            model.updateChannel(summary.id, ChannelEdit(pinned: !summary.channel.pinned))
        }
        Button("Customise", systemImage: "paintbrush") { customising = ChannelRoute(id: summary.id) }
        Button("Mark all read", systemImage: "checkmark.circle") { model.markAllRead(channel: summary.id) }
        Button("Remove", systemImage: "trash", role: .destructive) { model.unfollow(topic: summary.channel.topic) }
    }
}

private struct PinnedTile: View {
    let summary: ChannelSummary
    @Environment(\.theme) private var theme

    var body: some View {
        let channel = summary.channel
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top) {
                IconTile(icon: ChannelIcon(raw: channel.icon, topic: channel.topic), hue: channel.hue)
                Spacer(minLength: 0)
                if summary.unread > 0 { CountBadge(count: summary.unread, prominent: true) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(channel.displayName).font(.headline).foregroundStyle(theme.ink).lineLimit(1)
                if let text = summary.lastTitle ?? summary.lastBody {
                    Text(text).font(.footnote).foregroundStyle(theme.ink2).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
        }
        .padding(Space.s3 + 2)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .cardSurface(tint: theme.tint(channel.hue), lit: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("channels.tile")
    }
}

private struct ChannelRow: View {
    let summary: ChannelSummary
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let channel = summary.channel
        HStack(spacing: Space.s3) {
            IconTile(icon: ChannelIcon(raw: channel.icon, topic: channel.topic), hue: channel.hue)
            VStack(alignment: .leading, spacing: 1) {
                Text(channel.displayName).font(.callout.weight(.semibold)).foregroundStyle(theme.ink).lineLimit(1)
                if let text = summary.lastTitle ?? summary.lastBody {
                    Text(text).font(.footnote).foregroundStyle(theme.ink2).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: 6) {
                if let time = summary.lastTime { RelativeTimeText(time: time).font(.caption).foregroundStyle(theme.ink2) }
                if summary.unread > 0 {
                    CountBadge(count: summary.unread, prominent: true)
                } else if let until = channel.muteUntil, until > InboxStore.now() {
                    Image(systemName: "bell.slash.fill").font(.caption).foregroundStyle(theme.ink2).accessibilityLabel("Muted")
                }
            }
        }
        .padding(.horizontal, Space.s3 + 2)
        .padding(.vertical, 11)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("channels.row")
    }
}

/// Follow a channel by its topic name.
struct AddChannelSheet: View {
    let model: AppModel
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.s3) {
                SectionLabel(title: "Topic")
                TextField("media backup alerts", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(add)
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: 50)
                    .wellSurface(radius: 16)
                    .accessibilityIdentifier("topics.field")
                Text("Topic names: letters, digits, - and _. Separate several with spaces or commas.")
                    .font(.footnote).foregroundStyle(theme.ink2)
                Button("Add", action: add).buttonStyle(.pill).frame(maxWidth: .infinity)
                    .disabled(Topics.parse(text).isEmpty)
                    .accessibilityIdentifier("topics.add")
                Spacer()
            }
            .padding(Space.inset)
            .themedBackdrop()
            .navigationTitle("Add channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private func add() {
        model.follow(text)
        dismiss()
    }
}
