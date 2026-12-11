import InboxCore
import InboxStore
import SwiftUI

/// The name the phone shows, from Config/Brand.xcconfig through the Info.plist.
let brandName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

/// Everything that decides how the bars look: when one changes, the system bars are restyled.
private struct BarInputs: Equatable {
    let theme: Theme
    let typeSize: DynamicTypeSize
    let boldText: Bool
}

struct RootView: View {
    let model: AppModel
    @State private var themes = ThemeStore()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibility

    var body: some View {
        let theme = themes.theme(for: colorScheme).adjusted(increaseContrast: contrast == .increased, reduceTransparency: reduceTransparency)
        Group {
            if model.isPaired {
                MainTabs(model: model)
            } else {
                SetupView(model: model)
            }
        }
        .environment(\.theme, theme)
        .environment(\.channelGlow, themes.channelGlow)
        .environment(themes)
        .preferredColorScheme(themes.presentationScheme(for: theme))
        .tint(theme.accentText)
        .toastHost()
        .onChange(of: BarInputs(theme: theme, typeSize: typeSize, boldText: legibility == .bold), initial: true) { _, inputs in
            NavigationBarStyle.apply(inputs.theme, typeSize: inputs.typeSize, boldText: inputs.boldText)
        }
        .task {
            MinuteTicker.shared.start()
            await model.start()
        }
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
