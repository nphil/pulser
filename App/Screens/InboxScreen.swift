import InboxCore
import InboxStore
import SwiftUI

/// A message to show in the sheet.
struct MessageRef: Identifiable, Hashable {
    let id: Int64
}

enum CardActions {
    @MainActor
    static func run(_ button: CardModel.Button, openURL: OpenURLAction) {
        switch button.kind {
        case .view:
            if let url = URL(string: button.value) { openURL(url) }
        case .copy:
            UIPasteboard.general.string = button.value
            Haptics.success()
            ToastCenter.shared.show("Copied")
        }
    }
}

/// The inbox (PLAN 6.3): a summary line, the All / Unread / Important filter, day sections of cards, bundles.
struct InboxScreen: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.selectTab) private var selectTab
    @State private var message: MessageRef?
    @State private var path: [ChannelRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Text(InboxSummary.line(unread: model.unread, attention: model.attention))
                    .font(.subheadline).foregroundStyle(theme.ink2)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Space.inset, bottom: 0, trailing: Space.inset))
                banners
                filter
                content
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .themedBackdrop()
            .scrollTelemetry("Inbox")
            .environment(\.defaultMinListRowHeight, 1)
            .navigationTitle("Inbox")
            .navigationDestination(for: ChannelRoute.self) { ChannelScreen(model: model, id: $0.id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Show", selection: $model.filter) {
                            Text("All").tag(InboxFilter.all)
                            Text("Unread").tag(InboxFilter.unread)
                            Text("Important").tag(InboxFilter.important)
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease").foregroundStyle(theme.ink).accessibilityLabel("Show")
                    }
                    .accessibilityIdentifier("inbox.filterMenu")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Mark all read", systemImage: "checkmark.circle") { model.markAllRead() }
                            .accessibilityIdentifier("inbox.markAll")
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(theme.ink).accessibilityLabel("More")
                    }
                    .accessibilityIdentifier("inbox.menu")
                }
            }
            .refreshable { await model.start() }
            .sheet(item: $message) { ref in MessageSheet(model: model, id: ref.id).themedSheet() }
            .onChange(of: model.pendingOpen) { _, id in
                guard let id else { return }
                message = MessageRef(id: id)
                model.pendingOpen = nil
            }
        }
    }

    /// UI tests can hold the loading skeleton on screen (`-fakeLoading YES`).
    private var showsLoading: Bool {
        #if DEBUG
        AppEnvironment.isFake && UserDefaults.standard.bool(forKey: "fakeLoading")
        #else
        false
        #endif
    }

    // MARK: pieces

    @ViewBuilder
    private var banners: some View {
        if let notice = notice {
            notice
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.s1, bottom: Space.s2))
        }
        if !model.incompleteChannels.isEmpty {
            NoticeBanner(
                symbol: "clock.badge.exclamationmark",
                title: "Some older messages could not be loaded",
                message: model.incompleteChannels.map(\.displayName).joined(separator: ", "), tone: .warning,
                identifier: "status.history")
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.s1, bottom: Space.s2))
        }
    }

    private var notice: NoticeBanner? {
        if let problem = model.storeProblem {
            return NoticeBanner(symbol: "exclamationmark.triangle", title: "Messages cannot be kept", message: problem, tone: .danger, identifier: "state.error")
        }
        switch model.link {
        case .away:
            let age = model.lastLiveAt.map { "Showing messages as of " + $0.formatted(.relative(presentation: .numeric, unitsStyle: .wide)) + "." }
            return NoticeBanner(
                symbol: "wifi.slash", title: "Away from home", message: age ?? "History catches up on home Wi-Fi or Tailscale.",
                actionTitle: "Retry", action: { Task { await model.start() } }, identifier: "state.offline")
        default:
            return nil
        }
    }

    private var filter: some View {
        SegmentedFilter(
            options: [
                .init(value: InboxFilter.all, title: "All"),
                .init(value: .unread, title: "Unread", count: model.unread),
                .init(value: .important, title: "Important", count: model.attention),
            ],
            selection: $model.filter, identifier: "inbox.filter")
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(rowInsets(top: Space.s3, bottom: 2))
    }

    @ViewBuilder
    private var content: some View {
        if !model.inboxLoaded || showsLoading {
            SkeletonList()
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.s1, bottom: Space.s1))
        } else if model.inboxDays.isEmpty {
            emptyState
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.s4, bottom: Space.s1))
        } else {
            ForEach(model.inboxDays) { day in
                SectionLabel(title: day.title)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(rowInsets(top: Space.s4, bottom: 0))
                ForEach(day.items) { item in
                    row(item)
                }
            }
            if model.hasMore {
                ProgressView().frame(maxWidth: .infinity).padding(Space.s3)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .onAppear { model.loadMore() }
                    .accessibilityIdentifier("inbox.more")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch model.filter {
        case .all:
            EmptyState(
                title: "Nothing yet", message: "Alerts from your channels arrive here.", systemImage: "tray",
                action: .init(title: "Add a channel", systemImage: "plus") { selectTab(.channels) }, identifier: "inbox.empty")
        case .unread:
            EmptyState(title: "All caught up", message: "Nothing unread.", systemImage: "checkmark.circle", identifier: "inbox.empty")
        case .important:
            EmptyState(title: "Nothing important", message: "High and urgent messages show here.", systemImage: "exclamationmark.circle", identifier: "inbox.empty")
        }
    }

    @ViewBuilder
    private func row(_ item: InboxItem) -> some View {
        switch item {
        case .card(let card):
            MessageCard(
                model: card, open: { message = MessageRef(id: card.id) }, run: { CardActions.run($0, openURL: openURL) },
                toggleMore: { model.toggleBundle($0) })
                .equatable()
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: 6, bottom: 6))
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if card.read {
                        Button("Unread", systemImage: "envelope.badge") { model.markUnread(card.id) }.tint(theme.accentText)
                    } else {
                        Button("Read", systemImage: "envelope.open") { model.markRead(card.id) }.tint(theme.accentText)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Delete", systemImage: "trash", role: .destructive) { model.delete(card.id) }
                }
                .contextMenu { CardMenu(model: model, card: card, open: { message = MessageRef(id: card.id) }) }
        case .more(let more):
            ShowFewerRow(more: more, toggle: { model.toggleBundle($0) })
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: 0, bottom: 0))
        }
    }

    private func rowInsets(top: CGFloat, bottom: CGFloat) -> EdgeInsets {
        EdgeInsets(top: top, leading: Space.inset, bottom: bottom, trailing: Space.inset)
    }
}

/// The long-press menu of a card.
struct CardMenu: View {
    let model: AppModel
    let card: CardModel
    let open: () -> Void

    var body: some View {
        Button("Open", systemImage: "arrow.up.forward.square", action: open)
        if card.read {
            Button("Mark unread", systemImage: "envelope.badge") { model.markUnread(card.id) }
        } else {
            Button("Mark read", systemImage: "envelope.open") { model.markRead(card.id) }
        }
        if let text = card.plainBody ?? card.title {
            Button("Copy text", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = text
                ToastCenter.shared.show("Copied")
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { model.delete(card.id) }
    }
}
