import InboxCore
import InboxStore
import SwiftUI

/// One channel: a hero with its state, then its messages by day on a wash of its colour.
struct ChannelScreen: View {
    let model: AppModel
    let id: Int64

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var limit = AppModel.pageSize
    @State private var days: [InboxDay] = []
    @State private var hasMore = false
    @State private var loaded = false
    @State private var message: MessageRef?
    @State private var customising = false
    @State private var rules = false
    @State private var confirmClear = false
    @State private var confirmRemove = false

    private var summary: ChannelSummary? { model.channels.first { $0.id == id } }
    /// The hero scrolls away over this many 4 pt steps; the bar's title takes over as it goes.
    private static let titleStep = 40
    @State private var chrome = ScrollStep(offset: 0, cap: 0)

    var body: some View {
        List {
            if let channel = summary?.channel {
                hero(channel, unread: summary?.unread ?? 0)
                    .opacity(1 - 0.6 * chrome.progress(over: Self.titleStep))
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Space.inset, bottom: Space.s5, trailing: Space.inset))
                if let before = channel.historyIncompleteBefore {
                    NoticeBanner(
                        symbol: "clock.badge.exclamationmark", title: "Older messages may be missing",
                        message: "Before " + Date(timeIntervalSince1970: TimeInterval(before)).formatted(date: .abbreviated, time: .shortened) + ".",
                        tone: .warning, identifier: "channel.incomplete")
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Space.inset, bottom: Space.s2, trailing: Space.inset))
                }
                if !loaded {
                    SkeletonList(rows: 2)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Space.inset, bottom: 0, trailing: Space.inset))
                } else if days.isEmpty {
                    EmptyState(title: "No messages", message: "Alerts for this channel show up here.", systemImage: "tray", identifier: "channel.empty")
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                } else {
                    ForEach(days) { day in
                        SectionLabel(title: day.title, trailing: "\(day.count)")
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: Space.s3, leading: Space.inset, bottom: 0, trailing: Space.inset))
                        ForEach(day.items) { item in
                            if case .card(let card) = item {
                                MessageCard(
                                    model: card, showsChannel: true, open: { message = MessageRef(id: card.id) },
                                    run: { CardActions.run($0, openURL: openURL) }, toggleMore: { _ in })
                                    .equatable()
                                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 6, leading: Space.inset, bottom: 6, trailing: Space.inset))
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
                            }
                        }
                    }
                    if hasMore {
                        ProgressView().frame(maxWidth: .infinity).padding(Space.s3)
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                            .onAppear { limit += AppModel.pageSize }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .background {
            ZStack(alignment: .top) {
                BackdropView()
                if let hue = summary?.channel.hue { ChannelPageWash(hue: hue) }
            }
        }
        .scrollTelemetry("Channel")
        .scrollStep(cap: CGFloat(Self.titleStep) * ScrollStep.size) { if $0 != chrome { chrome = $0 } }
        .navigationTitle(chrome.value >= Self.titleStep ? (summary?.channel.displayName ?? "Channel") : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(item: $message) { MessageSheet(model: model, id: $0.id).themedSheet() }
        .sheet(isPresented: $customising) { CustomiseSheet(model: model, id: id).themedSheet() }
        .sheet(isPresented: $rules) { AlertRulesSheet(model: model, id: id).themedSheet() }
        .confirmationDialog("Delete every message in this channel from this phone?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) { model.clearHistory(channel: id) }
        }
        .confirmationDialog("Stop following this channel?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let topic = summary?.channel.topic { model.unfollow(topic: topic) }
                dismiss()
            }
        }
        .task(id: limit) { await observe() }
    }

    // MARK: pieces

    private func hero(_ channel: ChannelRecord, unread: Int) -> some View {
        VStack(spacing: 0) {
            IconTile(icon: ChannelIcon(raw: channel.icon, topic: channel.topic), hue: channel.hue, size: Size.heroTile, radius: Radius.heroTile)
            Text(channel.displayName).textRole(.hero).foregroundStyle(theme.ink).padding(.top, Space.s3).multilineTextAlignment(.center)
            Text(address(channel)).font(.system(.footnote, design: .monospaced).weight(.medium)).foregroundStyle(theme.ink2)
                .padding(.top, 2).multilineTextAlignment(.center)
            ChipFlow {
                if let until = channel.muteUntil, until > InboxStore.now() {
                    StatusChip(text: muteText(until), symbol: "bell.slash.fill", tone: .warning)
                } else {
                    let rules = ChannelAlertRules.detect(channel.priorityRules)
                    StatusChip(text: rules.map { AlertRulesSheet.thresholdTitle($0.threshold) } ?? "Custom alerts", symbol: "bell")
                    if rules?.breaksThroughFocus == true { StatusChip(text: "Breaks through Focus", symbol: "clock") }
                }
                if unread > 0 { StatusChip(text: "\(unread) unread", symbol: "circle.fill") }
            }
            .padding(.top, Space.s3)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("channel.hero")
    }

    private func address(_ channel: ChannelRecord) -> String {
        let host = model.settings.ntfyOrigin.flatMap { URL(string: $0)?.host() }
        return [channel.topic, host].compactMap { $0 }.joined(separator: " · ")
    }

    private func muteText(_ until: Int) -> String {
        if MuteChoice.isIndefinite(until: until, now: InboxStore.now()) { return "Muted" }
        return "Muted until " + Date(timeIntervalSince1970: TimeInterval(until)).formatted(date: .omitted, time: .shortened)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Mute for 1 hour", systemImage: "moon") { model.mute(id, .oneHour) }
                Button("Mute until tomorrow", systemImage: "sunrise") { model.mute(id, .untilTomorrow) }
                Button("Mute until I turn it back on", systemImage: "bell.slash") { model.mute(id, .untilTurnedOn) }
                Button("Alerts on", systemImage: "bell") { model.mute(id, .off) }
            } label: {
                let muted = (summary?.channel.muteUntil ?? 0) > InboxStore.now()
                Image(systemName: muted ? "bell.slash.fill" : "bell").accessibilityLabel(muted ? "Muted" : "Alerts")
            }
            .accessibilityIdentifier("channel.bell")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Customise", systemImage: "paintbrush") { customising = true }
                Button("Alert rules", systemImage: "slider.horizontal.3") { rules = true }
                Button("Mark all read", systemImage: "checkmark.circle") { model.markAllRead(channel: id) }
                Button("Send a test", systemImage: "paperplane") { Task { await model.sendTest() } }
                Button("Clear history", systemImage: "trash", role: .destructive) { confirmClear = true }
                Button("Remove", systemImage: "minus.circle", role: .destructive) { confirmRemove = true }
            } label: {
                Image(systemName: "ellipsis").accessibilityLabel("More")
            }
            .accessibilityIdentifier("channel.menu")
        }
    }

    private func observe() async {
        let store = model.store, channel = id
        do {
            for try await page in store.observeChannelPage(channel: channel, limit: limit) {
                let rows = page.rows, now = InboxStore.now()
                let built = await Task.detached(priority: .userInitiated) {
                    InboxModels.days(rows: rows, store: store, open: [], bundling: false, now: now)
                }.value
                days = built
                hasMore = page.next != nil
                loaded = true
            }
        } catch {
            days = []
            loaded = true
        }
    }
}
