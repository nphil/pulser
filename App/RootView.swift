import InboxCore
import InboxStore
import SwiftUI

/// The name the phone shows, from Config/Brand.xcconfig through the Info.plist.
let brandName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.isPaired {
                InboxView(model: model)
            } else {
                SetupView(model: model)
            }
        }
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.start() } }
        }
    }
}

/// First run: where the ntfy server and the relay are, and the one-time pairing code.
struct SetupView: View {
    let model: AppModel
    @State private var ntfyURL = ""
    @State private var ntfyToken = ""
    @State private var relayURL = ""
    @State private var code = ""
    @State private var topics = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("ntfy server") {
                    TextField("Address", text: $ntfyURL)
                        .keyboardType(.URL)
                        .accessibilityIdentifier("setup.ntfy.url")
                    SecureField("Access token", text: $ntfyToken)
                        .accessibilityIdentifier("setup.ntfy.token")
                }
                Section {
                    TextField("Address", text: $relayURL)
                        .keyboardType(.URL)
                        .accessibilityIdentifier("setup.relay.url")
                    TextField("Pairing code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .accessibilityIdentifier("setup.relay.code")
                } header: {
                    Text("Notification relay")
                } footer: {
                    Text("Make a pairing code on the relay page. It works once, for 10 minutes.")
                }
                Section {
                    TextField("media backup alerts", text: $topics)
                        .accessibilityIdentifier("setup.topics")
                } header: {
                    Text("Channels")
                } footer: {
                    Text("Topic names separated by spaces or commas. You can change them later.")
                }
                Section {
                    Button {
                        Task {
                            await model.connect(
                                ntfyURL: ntfyURL, ntfyToken: ntfyToken, relayURL: relayURL, code: code, topicsText: topics)
                        }
                    } label: {
                        HStack {
                            Text("Connect")
                            if model.isConnecting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(model.isConnecting)
                    .accessibilityIdentifier("setup.connect")
                    if let error = model.setupError {
                        Label(error, systemImage: "exclamationmark.triangle").accessibilityIdentifier("setup.error")
                    }
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(brandName)
        }
    }
}

/// The plain list. The real design comes in phase 3.
struct InboxView: View {
    @Bindable var model: AppModel
    @State private var path: [Int64] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Text(model.statusLine).accessibilityIdentifier("status.line")
                    Text(model.registrationNote).font(.footnote).accessibilityIdentifier("status.registration")
                    if model.registrationPending {
                        Text("A change is waiting to reach the relay.").font(.footnote)
                    }
                    if !model.incompleteChannels.isEmpty {
                        Text("Some older messages could not be loaded: " + model.incompleteChannels.map(\.displayName).joined(separator: ", ") + ".")
                            .font(.footnote)
                            .accessibilityIdentifier("status.history")
                    }
                    if let problem = model.storeProblem { Label(problem, systemImage: "exclamationmark.triangle") }
                }
                Section {
                    Button {
                        Task { await model.sendTest() }
                    } label: {
                        HStack {
                            Text("Send a test")
                            if model.isSendingTest { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(model.isSendingTest)
                    .accessibilityIdentifier("inbox.sendTest")
                    if !model.testNote.isEmpty { Text(model.testNote).font(.footnote).accessibilityIdentifier("inbox.testNote") }
                }
                Section {
                    Picker("Show", selection: $model.filter) {
                        Text("All").tag(InboxFilter.all)
                        Text("Unread").tag(InboxFilter.unread)
                        Text("Important").tag(InboxFilter.important)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("inbox.filter")
                }
                if let found = model.searchResults {
                    Section("Found") {
                        if found.isEmpty { Text("Nothing found").foregroundStyle(.secondary) }
                        ForEach(found) { MessageLink(row: $0) }
                    }
                } else if model.rows.isEmpty {
                    Section("Messages") {
                        Text("No messages yet").foregroundStyle(.secondary).accessibilityIdentifier("inbox.empty")
                    }
                } else {
                    DayList(rows: model.rows, hasMore: model.hasMore, loadMore: model.loadMore)
                }
            }
            .searchable(text: $model.searchText, prompt: "Search messages")
            .navigationTitle(brandName)
            .navigationDestination(for: Int64.self) { MessageView(model: model, id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink("Settings") { SettingsView(model: model) }
                        .accessibilityIdentifier("nav.settings")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink("Channels") { TopicsView(model: model) }
                        .accessibilityIdentifier("nav.topics")
                    NavigationLink("Debug") { DebugView(model: model, probe: ProbeModel.shared) }
                        .accessibilityIdentifier("nav.debug")
                }
            }
            .refreshable { await model.start() }
            .onChange(of: model.pendingOpen) { _, id in
                guard let id else { return }
                path = [id]
                model.pendingOpen = nil
            }
        }
    }
}

/// Newest first, split by calendar day.
struct DayList: View {
    let rows: [MessageRow]
    let hasMore: Bool
    let loadMore: () -> Void

    var body: some View {
        let sections = DaySections.group(times: rows.map(\.time), now: Int(Date().timeIntervalSince1970), calendar: .current)
        ForEach(sections, id: \.dayStart) { section in
            Section(title(section.label)) {
                ForEach(rows[section.range]) { MessageLink(row: $0) }
            }
        }
        if hasMore {
            Button("Load more", action: loadMore).accessibilityIdentifier("inbox.more")
        }
    }

    private func title(_ label: DayLabel) -> String {
        switch label {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .date(let start): Date(timeIntervalSince1970: TimeInterval(start)).formatted(date: .complete, time: .omitted)
        }
    }
}

struct MessageLink: View {
    let row: MessageRow

    var body: some View {
        NavigationLink(value: row.id) { ItemRow(row: row) }
            .accessibilityIdentifier("inbox.row")
    }
}

struct ItemRow: View {
    let row: MessageRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.channelName).font(.caption).foregroundStyle(.secondary)
            if let title = row.title, !title.isEmpty { Text(title).font(.headline) }
            if let message = row.body, !message.isEmpty { Text(message).lineLimit(3) }
            if let file = row.attachment { Label(file.displayName, systemImage: "paperclip").font(.caption) }
            Text(Date(timeIntervalSince1970: TimeInterval(row.time)), style: .relative)
                .font(.caption2).foregroundStyle(.secondary)
        }
        .fontWeight(row.read ? .regular : .semibold)
    }
}

/// One message: its text, its file with the state it is in, and the actions the sender attached.
struct MessageView: View {
    let model: AppModel
    let id: Int64
    @State private var detail: MessageDetail?
    @State private var preview: FileRef?
    @State private var saving: FileRef?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let detail {
                let row = detail.row
                Section {
                    Text(row.channelName).font(.caption).foregroundStyle(.secondary)
                    if let title = row.title, !title.isEmpty { Text(title).font(.headline) }
                    if let message = row.body, !message.isEmpty { Text(message).textSelection(.enabled) }
                    if row.truncated { Text("This message was shortened.").font(.footnote) }
                    Text(Date(timeIntervalSince1970: TimeInterval(row.time)).formatted(date: .abbreviated, time: .standard))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let file = row.attachment {
                    Section("File") { AttachmentView(model: model, messageId: row.id, file: file, preview: $preview, saving: $saving) }
                }
                let links = detail.actions.filter { $0.action == "view" }
                if !links.isEmpty {
                    Section("Actions") {
                        ForEach(Array(links.enumerated()), id: \.offset) { _, action in
                            if let text = action.url, let url = URL(string: text) { Link(action.label, destination: url) }
                        }
                    }
                }
            } else {
                Text("This message is no longer here.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Message")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if detail != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Mark unread") { model.markUnread(id); dismiss() }
                    Button("Delete", role: .destructive) { model.delete(id); dismiss() }
                }
            }
        }
        .task(id: id) {
            model.markRead(id)
            do {
                for try await value in model.store.observeMessage(id: id) { detail = value }
            } catch {
                detail = nil
            }
        }
        .sheet(item: $preview) { QuickLookView(url: $0.url) }
        .sheet(item: $saving) { SaveToFilesView(url: $0.url) }
    }
}

/// The file's state in words (PLAN 5.8): every state says what happens next.
struct AttachmentView: View {
    let model: AppModel
    let messageId: Int64
    let file: AttachmentInfo
    @Binding var preview: FileRef?
    @Binding var saving: FileRef?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(file.displayName, systemImage: "paperclip").font(.headline)
            if let size = file.bytes ?? file.size {
                Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption).foregroundStyle(.secondary)
            }
        }
        switch file.state {
        case .ready:
            if let path = file.path, AppFiles.fileExists(path) {
                let url = AppFiles.fileURL(path)
                Button("Open") { preview = FileRef(url: url) }.accessibilityIdentifier("file.open")
                Button("Save to Files") { saving = FileRef(url: url) }.accessibilityIdentifier("file.save")
                ShareLink(item: url) { Text("Share") }.accessibilityIdentifier("file.share")
            } else {
                Text("The file is no longer on this phone.").font(.footnote)
                Button("Download again") { model.downloadAttachment(messageId) }
            }
        case .downloading:
            HStack { ProgressView(); Text("Downloading…") }
            Button("Stop") { model.cancelAttachment(messageId) }
        case .waitingForHome:
            Text("Available at home. It downloads when the phone reaches the home server.").font(.footnote)
            Button("Try now") { model.downloadAttachment(messageId) }
        case .notDownloaded:
            Button("Download") { model.downloadAttachment(messageId) }.accessibilityIdentifier("file.download")
        case .expired:
            Text("The server has deleted this file.").font(.footnote)
        case .failed:
            Text(file.error ?? "The download failed.").font(.footnote)
            Button("Try again") { model.downloadAttachment(messageId) }
        }
    }
}

struct ChannelRoute: Hashable {
    let id: Int64
}

/// The channels the phone follows, with what is unread in each.
struct TopicsView: View {
    let model: AppModel
    @State private var newTopics = ""

    var body: some View {
        List {
            Section {
                TextField("Add channels", text: $newTopics)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(add)
                    .accessibilityIdentifier("topics.field")
                Button("Add", action: add).accessibilityIdentifier("topics.add")
            } footer: {
                Text("Topic names: letters, digits, - and _.")
            }
            Section("Following") {
                ForEach(model.channels.filter { $0.channel.subscribed }) { summary in
                    NavigationLink(value: ChannelRoute(id: summary.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(summary.channel.displayName)
                                if summary.unread > 0 { Spacer(); Text("\(summary.unread)").foregroundStyle(.secondary) }
                            }
                            if let text = summary.lastTitle ?? summary.lastBody {
                                Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let shown = model.channels.filter { $0.channel.subscribed }
                    for index in offsets { model.unfollow(topic: shown[index].channel.topic) }
                }
            }
        }
        .navigationTitle("Channels")
        .navigationDestination(for: ChannelRoute.self) { ChannelView(model: model, id: $0.id) }
    }

    private func add() {
        model.follow(newTopics)
        newTopics = ""
    }
}

/// One channel: its messages, mute, and lowering how loudly its priorities alert.
struct ChannelView: View {
    let model: AppModel
    let id: Int64
    @State private var limit = AppModel.pageSize
    @State private var page: MessagePage?

    private var summary: ChannelSummary? { model.channels.first { $0.id == id } }

    var body: some View {
        List {
            if let channel = summary?.channel {
                if let before = channel.historyIncompleteBefore {
                    Section {
                        Text("Messages before \(Date(timeIntervalSince1970: TimeInterval(before)).formatted(date: .abbreviated, time: .shortened)) may be missing.")
                            .font(.footnote)
                    }
                }
                Section {
                    Menu(muteTitle(channel)) {
                        Button("Mute for 1 hour") { model.mute(id, hours: 1) }
                        Button("Mute for 8 hours") { model.mute(id, hours: 8) }
                        Button("Mute until I turn it on") { model.mute(id, hours: nil) }
                        Button("Unmute") { model.mute(id, hours: 0) }
                    }
                    ForEach([3, 4, 5], id: \.self) { priority in
                        Picker("Priority \(priority)", selection: levelBinding(channel, priority)) {
                            Text("Default").tag("default")
                            Text("Off").tag("none")
                            Text("Quiet").tag("passive")
                            Text("Normal").tag("active")
                        }
                    }
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("These can only make alerts quieter than the default.")
                }
                Section("Messages") {
                    if let rows = page?.rows, !rows.isEmpty {
                        ForEach(rows) { MessageLink(row: $0) }
                        if page?.next != nil { Button("Load more") { limit += AppModel.pageSize } }
                    } else {
                        Text("No messages yet").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(summary?.channel.displayName ?? "Channel")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Mark all read") { model.markAllRead(channel: id) }
            }
        }
        .task(id: limit) {
            do {
                for try await value in model.store.observeChannelPage(channel: id, limit: limit) { page = value }
            } catch {
                page = nil
            }
        }
    }

    private func muteTitle(_ channel: ChannelRecord) -> String {
        guard let until = channel.muteUntil, until > Int(Date().timeIntervalSince1970) else { return "Mute" }
        return "Muted until " + Date(timeIntervalSince1970: TimeInterval(until)).formatted(date: .abbreviated, time: .shortened)
    }

    private func levelBinding(_ channel: ChannelRecord, _ priority: Int) -> Binding<String> {
        Binding(
            get: { channel.priorityRules[priority]?.level.rawValue ?? "default" },
            set: { value in
                var rules = channel.priorityRules
                if value == "default" { rules[priority] = nil } else if let level = RuleLevel(rawValue: value) {
                    rules[priority] = RuleEntry(level: level, sound: nil)
                }
                model.updateChannel(id, ChannelEdit(priorityRules: rules))
            })
    }
}

/// How long messages are kept and how files are fetched.
struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Keep messages", selection: Binding(get: { model.settings.retentionDays }, set: { model.setRetention(days: $0) })) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("Forever").tag(0)
                }
            } footer: {
                Text("Older messages are deleted when the app starts.")
            }
            Section {
                Picker("Download files", selection: Binding(get: { model.settings.autoDownload }, set: { model.setAutoDownload($0) })) {
                    Text("Always").tag(AutoDownload.always)
                    Text("Under 25 MB").tag(AutoDownload.under25MB)
                    Text("Only when I tap").tag(AutoDownload.onlyOnTap)
                }
                Toggle("Load files from other sites", isOn: Binding(get: { model.settings.loadOtherSites }, set: { model.setLoadOtherSites($0) }))
                Button("Delete downloaded files", role: .destructive) { model.clearDownloads() }
            } footer: {
                Text("Files on your ntfy server download at home. Files on other sites download only when you tap, unless the switch is on.")
            }
        }
        .navigationTitle("Settings")
    }
}

/// The WP0.3 probe's diagnostics plus what the relay connection is doing.
struct DebugView: View {
    let model: AppModel
    let probe: ProbeModel

    var body: some View {
        List {
            Section("Relay") {
                row("Device id", model.deviceIdText)
                row("Registration", model.registrationNote)
                row("ntfy server", model.ntfyReachable.map { $0 ? "reachable" : "not reachable" } ?? "not checked")
                Button("Check the ntfy server") { Task { await model.checkNtfy() } }
                row("Waiting for home", model.registrationPending ? "yes" : "no")
                Button("Register again now") { Task { await model.reconcileRegistration(force: true) } }
            }
            Section("Notifications") {
                row("Permission", probe.permission)
                row("Push environment", probe.apsEnvironment)
                if !probe.registrationError.isEmpty { row("Registration error", probe.registrationError) }
                Text(probe.token.isEmpty ? "waiting for Apple" : probe.token)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                Button("Copy token") { probe.copyToken() }.disabled(probe.token.isEmpty)
            }
            Section("Probe files") {
                row("Challenge", probe.challengeStatus)
                row("Avatar", probe.avatarStatus)
            }
            Section("Last push the extension handled") {
                if let result = probe.lastResult {
                    row("Time", result.time.formatted(date: .abbreviated, time: .standard))
                    row("Seal opened", result.opened.map(yesNo) ?? "not recorded")
                    row("Keychain challenge found", yesNo(result.keychainFound))
                    row("App Group file found", yesNo(result.appGroupFileFound))
                    row("Both match", yesNo(result.challengesEqual))
                    row("Picture read", yesNo(result.avatarRead))
                    row("Communication style applied", yesNo(result.styleApplied))
                    if !result.note.isEmpty { row("Note", result.note) }
                } else {
                    Text("No push handled yet")
                }
            }
        }
        .navigationTitle("Debug")
        .task { await probe.start() }
    }

    private func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) { Text(value).multilineTextAlignment(.trailing) }
    }
}
