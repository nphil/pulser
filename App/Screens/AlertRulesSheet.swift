import InboxCore
import InboxStore
import SwiftUI

/// Alert rules of one channel: which priorities alert, what happens to the rest, Focus and sound. Rules can only make alerts
/// quieter than the phone's defaults.
struct AlertRulesSheet: View {
    let model: AppModel
    let id: Int64

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var rules = ChannelAlertRules.standard
    @State private var custom = false
    @State private var runActions = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s2) {
                    if custom {
                        NoticeBanner(symbol: "slider.horizontal.3", title: "Custom rules", message: "These were set another way. Choosing below replaces them.")
                    }
                    SectionLabel(title: "Alert me for")
                    choices(AlertThreshold.allCases, selection: $rules.threshold, title: Self.thresholdTitle)
                    SectionLabel(title: "Quiet messages").padding(.top, Space.s3)
                    choices(QuietMode.allCases, selection: $rules.quiet, title: Self.quietTitle)
                    SectionLabel(title: "Alerts").padding(.top, Space.s3)
                    GroupCard {
                        Toggle("Break through Focus", isOn: $rules.breaksThroughFocus).padding(.horizontal, Space.s4).frame(minHeight: Size.rowMin)
                            .accessibilityIdentifier("rules.focus")
                        RowRule(leading: Space.s4)
                        Toggle("Play a sound", isOn: $rules.playsSound).padding(.horizontal, Space.s4).frame(minHeight: Size.rowMin)
                            .accessibilityIdentifier("rules.sound")
                        RowRule(leading: Space.s4)
                        Toggle("Run actions from alerts", isOn: $runActions).padding(.horizontal, Space.s4).frame(minHeight: Size.rowMin)
                            .accessibilityIdentifier("rules.actions")
                    }
                    Text("These can only make alerts quieter than the defaults. A message that does not alert still arrives in the app.")
                        .font(.footnote).foregroundStyle(theme.ink2).padding(.horizontal, Space.s1).padding(.top, Space.s1)
                }
                .padding(.horizontal, Space.inset)
                .padding(.bottom, Space.s5)
            }
            .themedBackdrop()
            .navigationTitle("Alert rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).buttonStyle(.glassProminent).accessibilityIdentifier("rules.done") }
            }
            .onAppear(perform: load)
            .onChange(of: rules) { custom = false }
        }
        .presentationDetents([.large])
    }

    private func choices<Value: Hashable & CaseIterable>(_ all: Value.AllCases, selection: Binding<Value>, title: @escaping (Value) -> String) -> some View where Value.AllCases: RandomAccessCollection {
        GroupCard {
            ForEach(Array(all.enumerated()), id: \.offset) { index, value in
                if index > 0 { RowRule(leading: Space.s4) }
                Button {
                    Haptics.selection()
                    selection.wrappedValue = value
                } label: {
                    HStack {
                        Text(title(value)).foregroundStyle(theme.ink)
                        Spacer()
                        if selection.wrappedValue == value { Image(systemName: "checkmark").foregroundStyle(theme.accentText).accessibilityHidden(true) }
                    }
                    .padding(.horizontal, Space.s4).frame(minHeight: Size.rowMin).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection.wrappedValue == value ? .isSelected : [])
            }
        }
    }

    static func thresholdTitle(_ value: AlertThreshold) -> String {
        switch value {
        case .everything: "Everything"
        case .highAndUrgent: "High and urgent"
        case .urgentOnly: "Urgent only"
        case .nothing: "Nothing"
        }
    }

    private static func quietTitle(_ value: QuietMode) -> String {
        switch value {
        case .silently: "Deliver silently"
        case .appOnly: "Only show in the app"
        }
    }

    private func load() {
        guard !loaded, let record = model.channels.first(where: { $0.id == id })?.channel else { return }
        loaded = true
        if let detected = ChannelAlertRules.detect(record.priorityRules) { rules = detected } else { custom = true }
        runActions = record.actionPolicy != "never"
    }

    private func save() {
        var edit = ChannelEdit(actionPolicy: .some(runActions ? nil : "never"))
        if !custom { edit.priorityRules = rules.overrides }
        model.updateChannel(id, edit)
        dismiss()
    }
}
