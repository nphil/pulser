import InboxCore
import InboxStore
import SwiftUI

/// The settings hub: one row per page.
struct SettingsScreen: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            List {
                Section {
                    link("Servers", symbol: "server.rack", id: "settings.servers", value: model.link == .live ? "Connected" : nil) { ServersPage(model: model) }
                    link("Delivery", symbol: "paperplane", id: "settings.delivery") { DeliveryPage(model: model) }
                    link("Notifications", symbol: "bell.badge", id: "settings.notifications") { NotificationsPage(model: model) }
                }
                Section {
                    link("Appearance", symbol: "paintpalette", id: "settings.appearance") { AppearancePage() }
                    link("Data", symbol: "externaldrive", id: "settings.data") { DataPage(model: model) }
                }
                Section {
                    link("Diagnostics", symbol: "stethoscope", id: "settings.diagnostics") { DiagnosticsPage(model: model, probe: ProbeModel.shared) }
                    link("About", symbol: "info.circle", id: "settings.about") { AboutPage() }
                }
            }
            .themedList(theme)
            .scrollTelemetry("Settings")
            .navigationTitle("Settings")
        }
    }

    private func link<Page: View>(
        _ title: String, symbol: String, id: String, value: String? = nil, @ViewBuilder page: () -> Page
    ) -> some View {
        NavigationLink {
            page()
        } label: {
            HStack(spacing: Space.s3) {
                Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(theme.accentText)
                    .frame(width: 32, height: 32)
                    .background(theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
                if let value { Text(value).font(.subheadline).foregroundStyle(theme.ink2) }
            }
        }
        .cardRow()
        .accessibilityIdentifier(id)
    }
}

/// A line of a settings page: a title and the value beside it.
struct ValueRow: View {
    let title: String
    let value: String
    var monospaced = false
    @Environment(\.theme) private var theme

    var body: some View {
        LabeledContent {
            Text(value).font(monospaced ? .system(.footnote, design: .monospaced) : .subheadline).foregroundStyle(theme.ink2)
                .multilineTextAlignment(.trailing).textSelection(.enabled)
        } label: {
            Text(title).foregroundStyle(theme.ink)
        }
    }
}

// MARK: pages

struct ServersPage: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        List {
            Section {
                ValueRow(title: "Connection", value: model.statusLine).accessibilityIdentifier("status.line")
                ValueRow(title: "ntfy server", value: model.settings.ntfyOrigin ?? "Not set")
                ValueRow(title: "Relay", value: model.settings.relayOrigin ?? "Not set")
                if !model.settings.deviceName.isEmpty { ValueRow(title: "This phone", value: model.settings.deviceName) }
            }
            .cardRow()
            Section {
                ValueRow(title: "Check", value: model.ntfyReachable.map { $0 ? "Reachable" : "Not reachable" } ?? "Not checked")
                Button("Check the ntfy server") { Task { await model.checkNtfy() } }
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("Servers")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DeliveryPage: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        List {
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
                if !model.testNote.isEmpty {
                    Text(model.testNote).font(.footnote).foregroundStyle(theme.ink2).accessibilityIdentifier("inbox.testNote")
                }
            } footer: {
                Text("Sends one message through the relay to this phone.").foregroundStyle(theme.ink2)
            }
            .cardRow()
            Section {
                Text(model.registrationNote).foregroundStyle(theme.ink).accessibilityIdentifier("status.registration")
                if model.registrationPending { Text("A change is waiting to reach the relay.").font(.footnote).foregroundStyle(theme.ink2) }
                Button("Register again now") { Task { await model.reconcileRegistration(force: true) } }
            } header: {
                Text("Registration").foregroundStyle(theme.ink2)
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("Delivery")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NotificationsPage: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var permissions: Permissions?

    var body: some View {
        List {
            if let permissions, !permissions.alerts {
                NoticeBanner(
                    symbol: "bell.slash", title: "Notifications are off", message: "Turn them on in the iPhone's Settings to get alerts.",
                    tone: .danger, actionTitle: "Open Settings",
                    action: { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } },
                    identifier: "state.permission")
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                ValueRow(title: "Alerts", value: permissions.map { $0.alerts ? "Allowed" : "Off" } ?? "Checking…")
                ValueRow(title: "Time Sensitive", value: permissions.map { $0.timeSensitive ? "Allowed" : "Off" } ?? "Checking…")
            }
            .cardRow()
            Section {
                Toggle("Show channel icons on alerts", isOn: Binding(
                    get: { model.settings.channelIconsOnAlerts }, set: { model.setChannelIconsOnAlerts($0) }))
            } footer: {
                Text("Each channel can also turn its own icon off.").foregroundStyle(theme.ink2)
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { permissions = await AppModel.currentPermissions() }
    }
}

struct AppearancePage: View {
    private enum Choice: Hashable { case system, light, dark }

    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var systemScheme
    @Environment(ThemeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    private let catalog = ThemeCatalog.bundled

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("One theme for dark, one for light.").font(.subheadline).foregroundStyle(theme.ink2)
                SegmentedFilter(
                    options: [
                        .init(value: Choice.system, title: "Match system"),
                        .init(value: .light, title: "Light"),
                        .init(value: .dark, title: "Dark"),
                    ],
                    selection: Binding(get: { choice }, set: apply), identifier: "appearance.mode")
                grid("Dark theme", mode: .dark)
                grid("Light theme", mode: .light)
                SectionLabel(title: "Look").padding(.top, Space.s2)
                Toggle("Channel glow on cards", isOn: Binding(get: { store.channelGlow }, set: { store.setChannelGlow($0) }))
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.rowMin)
                    .cardSurface()
                    .accessibilityIdentifier("appearance.glow")
            }
            .padding(.horizontal, Space.inset)
            .padding(.bottom, Space.s5)
        }
        .themedBackdrop()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.large)
    }

    private var choice: Choice {
        store.matchSystem ? .system : (store.fixedMode == .dark ? .dark : .light)
    }

    private func apply(_ choice: Choice) {
        switch choice {
        case .system: store.setAppearance(matchSystem: true, mode: ThemeMode(systemScheme), systemScheme: systemScheme)
        case .light: store.setAppearance(matchSystem: false, mode: .light, systemScheme: systemScheme)
        case .dark: store.setAppearance(matchSystem: false, mode: .dark, systemScheme: systemScheme)
        }
    }

    private func grid(_ title: String, mode: ThemeMode) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            SectionLabel(title: title, trailing: "\(catalog.themes(for: mode).count)").padding(.top, Space.s2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s3, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: Space.s3) {
                ForEach(catalog.themes(for: mode)) { option in
                    ThemeTile(theme: option, isSelected: store.isSelected(option)) {
                        Haptics.selection()
                        store.select(option)
                    }
                }
            }
        }
    }
}

struct DataPage: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme
    @State private var usage: (count: Int, bytes: Int)?

    var body: some View {
        List {
            Section {
                Picker("Keep messages", selection: Binding(get: { model.settings.retentionDays }, set: { model.setRetention(days: $0) })) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("Forever").tag(0)
                }
            } footer: {
                Text("Older messages are deleted when the app starts.").foregroundStyle(theme.ink2)
            }
            .cardRow()
            Section {
                Picker("Download files", selection: Binding(get: { model.settings.autoDownload }, set: { model.setAutoDownload($0) })) {
                    Text("Always").tag(AutoDownload.always)
                    Text("Under 25 MB").tag(AutoDownload.under25MB)
                    Text("Only when I tap").tag(AutoDownload.onlyOnTap)
                }
                Toggle("Load files from other sites", isOn: Binding(get: { model.settings.loadOtherSites }, set: { model.setLoadOtherSites($0) }))
            } footer: {
                Text("Files on your ntfy server download at home. Files on other sites download only when you tap, unless the switch is on.")
                    .foregroundStyle(theme.ink2)
            }
            .cardRow()
            Section {
                if let usage { ValueRow(title: "Downloaded files", value: "\(usage.count) · \(SizeText.format(usage.bytes))") }
                Button("Delete downloaded files", role: .destructive) {
                    model.clearDownloads()
                    Task { usage = await model.downloadsUsage() }
                }
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("Data")
        .navigationBarTitleDisplayMode(.inline)
        .task { usage = await model.downloadsUsage() }
    }
}

struct DiagnosticsPage: View {
    let model: AppModel
    let probe: ProbeModel
    @Environment(\.theme) private var theme
    private let scroll = ScrollLog.shared

    var body: some View {
        List {
            Section("Scrolling") {
                Toggle("Measure scrolling", isOn: Binding(get: { scroll.enabled }, set: { scroll.enabled = $0 }))
                    .accessibilityIdentifier("diag.scroll")
                if scroll.runs.isEmpty {
                    Text(scroll.enabled ? "Scroll a list, then come back." : "Turn on, scroll a list, come back.")
                        .font(.footnote).foregroundStyle(theme.ink2)
                } else {
                    ForEach(Array(scroll.runs.enumerated().reversed()), id: \.offset) { _, run in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(run.headline).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                            Text(run.details).font(.caption).foregroundStyle(theme.ink2)
                        }
                        .padding(.vertical, 2)
                    }
                    Button("Clear") { scroll.clear() }
                }
            }
            .cardRow()
            Section("Relay") {
                ValueRow(title: "Device id", value: model.deviceIdText, monospaced: true)
                ValueRow(title: "Registration", value: model.registrationNote)
                ValueRow(title: "ntfy server", value: model.ntfyReachable.map { $0 ? "reachable" : "not reachable" } ?? "not checked")
                ValueRow(title: "Waiting for home", value: model.registrationPending ? "yes" : "no")
            }
            .cardRow()
            Section("Notifications") {
                ValueRow(title: "Permission", value: probe.permission)
                ValueRow(title: "Push environment", value: probe.apsEnvironment)
                if !probe.registrationError.isEmpty { ValueRow(title: "Registration error", value: probe.registrationError) }
                Text(probe.token.isEmpty ? "waiting for Apple" : probe.token)
                    .font(.system(.footnote, design: .monospaced)).foregroundStyle(theme.ink2).textSelection(.enabled)
                Button("Copy token") { probe.copyToken() }.disabled(probe.token.isEmpty)
            }
            .cardRow()
            Section("Probe files") {
                ValueRow(title: "Challenge", value: probe.challengeStatus)
                ValueRow(title: "Avatar", value: probe.avatarStatus)
            }
            .cardRow()
            Section("Last push the extension handled") {
                if let result = probe.lastResult {
                    ValueRow(title: "Time", value: result.time.formatted(date: .abbreviated, time: .standard))
                    ValueRow(title: "Seal opened", value: result.opened.map(yesNo) ?? "not recorded")
                    ValueRow(title: "Keychain challenge found", value: yesNo(result.keychainFound))
                    ValueRow(title: "App Group file found", value: yesNo(result.appGroupFileFound))
                    ValueRow(title: "Both match", value: yesNo(result.challengesEqual))
                    ValueRow(title: "Picture read", value: yesNo(result.avatarRead))
                    ValueRow(title: "Communication style applied", value: yesNo(result.styleApplied))
                    if !result.note.isEmpty { ValueRow(title: "Note", value: result.note) }
                } else {
                    Text("No push handled yet").foregroundStyle(theme.ink2)
                }
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !AppEnvironment.isFake { await probe.start() } }
    }

    private func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }
}

struct AboutPage: View {
    @Environment(\.theme) private var theme

    private static let licences: [(name: String, licence: String)] = [
        ("ntfy-ios", "MIT: wire types, priorities, attachments, emoji table"),
        ("GRDB.swift", "MIT: the local database"),
        ("Manrope", "SIL Open Font License 1.1: titles"),
        ("Marquee Mobile theme runtime", "Ported: themes, tokens, type scale, motion"),
    ]

    var body: some View {
        List {
            Section {
                ValueRow(title: "App", value: brandName)
                ValueRow(title: "Version", value: AppEnvironment.appVersion)
            }
            .cardRow()
            Section("Licences") {
                ForEach(Self.licences, id: \.name) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).foregroundStyle(theme.ink)
                        Text(item.licence).font(.footnote).foregroundStyle(theme.ink2)
                    }
                }
            }
            .cardRow()
        }
        .themedList(theme)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
