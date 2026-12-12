import InboxCore
import InboxStore
import SwiftUI

struct ChannelRoute: Hashable, Identifiable {
    let id: Int64
}

/// The channels the phone follows: pinned ones as tiles, the rest in a group card. Draws the pre-built `ChannelsLayout`; the tiles
/// and rows are Equatable, so a change to one channel redraws one tile or row.
struct ChannelsScreen: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    @State private var adding = false
    @State private var customising: ChannelRoute?
    @State private var path: [ChannelRoute] = []

    var body: some View {
        let layout = model.channelsLayout
        NavigationStack(path: $path) {
            ScrollView {
                if layout.isEmpty {
                    EmptyState(
                        title: "No channels yet", message: "Follow a channel to get its alerts here.", systemImage: "square.grid.2x2",
                        action: .init(title: "Add a channel", systemImage: "plus") { adding = true }, identifier: "channels.empty")
                } else {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text(layout.summary).font(.subheadline).foregroundStyle(theme.ink2).padding(.bottom, Space.s1)
                        if !layout.pinned.isEmpty {
                            SectionLabel(title: "Pinned")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Space.s3)], spacing: Space.s3) {
                                ForEach(layout.pinned) { entry in
                                    NavigationLink(value: ChannelRoute(id: entry.id)) { PinnedTile(entry: entry).equatable() }
                                        .buttonStyle(.plain)
                                        .contextMenu { menu(entry) }
                                }
                            }
                        }
                        if !layout.others.isEmpty {
                            SectionLabel(title: layout.pinned.isEmpty ? "Channels" : "All channels")
                                .padding(.top, layout.pinned.isEmpty ? 0 : Space.s3)
                            GroupCard {
                                ForEach(Array(layout.others.enumerated()), id: \.element.id) { index, entry in
                                    if index > 0 { RowRule() }
                                    NavigationLink(value: ChannelRoute(id: entry.id)) { ChannelRow(entry: entry).equatable() }
                                        .buttonStyle(.plain)
                                        .contextMenu { menu(entry) }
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
            .navigationDestination(for: ChannelRoute.self) { ChannelScreen(model: model, id: $0.id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus").foregroundStyle(theme.ink).accessibilityLabel("Add channel") }
                        .accessibilityIdentifier("channels.add")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Mark all read", systemImage: "checkmark.circle") { model.markAllRead() }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(theme.ink).accessibilityLabel("More")
                    }
                    .accessibilityIdentifier("channels.menu")
                }
            }
            .sheet(isPresented: $adding) { AddChannelSheet(model: model).themedSheet() }
            .sheet(item: $customising) { route in CustomiseSheet(model: model, id: route.id).themedSheet() }
        }
    }

    @ViewBuilder
    private func menu(_ entry: ChannelsLayout.Entry) -> some View {
        Button(entry.pinned ? "Unpin" : "Pin", systemImage: entry.pinned ? "pin.slash" : "pin") {
            model.updateChannel(entry.id, ChannelEdit(pinned: !entry.pinned))
        }
        Button("Customise", systemImage: "paintbrush") { customising = ChannelRoute(id: entry.id) }
        Button("Mark all read", systemImage: "checkmark.circle") { model.markAllRead(channel: entry.id) }
        Button("Remove", systemImage: "trash", role: .destructive) { model.unfollow(topic: entry.topic) }
    }
}

private struct PinnedTile: View, Equatable {
    let entry: ChannelsLayout.Entry
    @Environment(\.theme) private var theme

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.entry == rhs.entry }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top) {
                IconTile(icon: entry.icon, hue: entry.hue)
                Spacer(minLength: 0)
                if entry.unread > 0 { CountBadge(count: entry.unread, prominent: true) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).font(.headline).foregroundStyle(theme.ink).lineLimit(1)
                if let text = entry.lastText {
                    Text(text).font(.footnote).foregroundStyle(theme.ink2).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
        }
        .padding(Space.s3 + 2)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .cardSurface(tint: theme.tint(entry.hue), lit: true, aspect: 1.4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("channels.tile")
    }
}

private struct ChannelRow: View, Equatable {
    let entry: ChannelsLayout.Entry
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.entry == rhs.entry }

    var body: some View {
        HStack(spacing: Space.s3) {
            IconTile(icon: entry.icon, hue: entry.hue)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).font(.body.weight(.medium)).foregroundStyle(theme.ink).lineLimit(1)
                if let text = entry.lastText {
                    Text(text).font(.subheadline).foregroundStyle(theme.ink2).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: 6) {
                if let time = entry.lastTime { RelativeTimeText(time: time).font(.caption).foregroundStyle(theme.ink2) }
                if entry.unread > 0 {
                    CountBadge(count: entry.unread)
                } else if entry.muted {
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
