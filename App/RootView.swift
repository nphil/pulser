import SwiftUI

struct RootView: View {
    let model: ProbeModel
    @Environment(\.scenePhase) private var scenePhase

    /// The name the phone shows, from Config/Brand.xcconfig through the Info.plist.
    private let brandName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

    var body: some View {
        NavigationStack {
            List {
                Section("Notifications") {
                    row("Permission", model.permission)
                    row("Push environment", model.apsEnvironment)
                    if !model.registrationError.isEmpty { row("Registration error", model.registrationError) }
                }
                Section("Apple token") {
                    Text(model.token.isEmpty ? "waiting for Apple" : model.token)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button("Copy token") { model.copyToken() }
                        .disabled(model.token.isEmpty)
                }
                Section("Written for the extension") {
                    row("Challenge", model.challengeStatus)
                    row("Avatar", model.avatarStatus)
                }
                Section("Last extension result") {
                    if let result = model.lastResult {
                        row("Time", result.time.formatted(date: .abbreviated, time: .standard))
                        row("Keychain challenge found", yesNo(result.keychainFound))
                        row("App Group file found", yesNo(result.appGroupFileFound))
                        row("Both match", yesNo(result.challengesEqual))
                        row("Avatar read", yesNo(result.avatarRead))
                        row("Communication style applied", yesNo(result.styleApplied))
                        if !result.note.isEmpty { row("Note", result.note) }
                    } else {
                        Text("No push handled yet")
                    }
                }
            }
            .navigationTitle(brandName)
        }
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.refresh() } }
    }

    private func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) { Text(value).multilineTextAlignment(.trailing) }
    }
}
