import InboxCore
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
    let model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(model.statusLine).accessibilityIdentifier("status.line")
                    if let reachable = model.ntfyReachable {
                        Text(reachable ? "ntfy server reachable." : "ntfy server not reachable.")
                    }
                    Text(model.registrationNote).font(.footnote).accessibilityIdentifier("status.registration")
                    if model.registrationPending {
                        Text("A change is waiting to reach the relay.").font(.footnote)
                    }
                    if let error = model.lastImportError { Label(error, systemImage: "exclamationmark.triangle") }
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
                Section("Messages") {
                    if model.items.isEmpty {
                        Text("No messages yet").foregroundStyle(.secondary).accessibilityIdentifier("inbox.empty")
                    }
                    ForEach(model.items) { item in
                        ItemRow(item: item)
                    }
                }
            }
            .navigationTitle(brandName)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink("Channels") { TopicsView(model: model) }
                        .accessibilityIdentifier("nav.topics")
                    NavigationLink("Debug") { DebugView(model: model, probe: ProbeModel.shared) }
                        .accessibilityIdentifier("nav.debug")
                }
            }
            .refreshable { await model.start() }
        }
    }
}

struct ItemRow: View {
    let item: InboxItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.topic).font(.caption).foregroundStyle(.secondary)
            if let title = item.title, !title.isEmpty { Text(title).font(.headline) }
            if let message = item.message, !message.isEmpty { Text(message) }
            Text(Date(timeIntervalSince1970: TimeInterval(item.time)), style: .relative)
                .font(.caption2).foregroundStyle(.secondary)
        }
        .fontWeight(item.read ? .regular : .semibold)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inbox.row")
    }
}

/// The channels the phone follows: a plain list editor.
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
                ForEach(model.settings.topics, id: \.self) { topic in Text(topic) }
                    .onDelete { offsets in
                        var topics = model.settings.topics
                        topics.remove(atOffsets: offsets)
                        model.setTopics(topics)
                    }
            }
        }
        .navigationTitle("Channels")
    }

    private func add() {
        let added = Topics.parse(newTopics)
        guard !added.isEmpty else { return }
        var seen = Set<String>()
        model.setTopics((model.settings.topics + added).filter { seen.insert($0).inserted })
        newTopics = ""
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
                row("Revision", String(model.settings.revision))
                row("Waiting for home", model.registrationPending ? "yes" : "no")
                Button("Register again now") { Task { await model.registerIfNeeded(force: true) } }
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
