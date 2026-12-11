import SwiftUI

enum AppTab: Hashable {
    case inbox, channels, settings, search
}

extension EnvironmentValues {
    /// Switches the tab bar to another tab.
    @Entry var selectTab: @MainActor (AppTab) -> Void = { _ in }
}

/// The three main tabs and the search tab (PLAN 6.2): stock tab bar, each tab in its own navigation stack.
struct MainTabs: View {
    @Bindable var model: AppModel
    @State private var tab: AppTab = .inbox

    var body: some View {
        TabView(selection: $tab) {
            Tab("Inbox", systemImage: "tray", value: AppTab.inbox) { InboxScreen(model: model) }
            Tab("Channels", systemImage: "square.grid.2x2", value: AppTab.channels) { ChannelsScreen(model: model) }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsScreen(model: model) }
            Tab(value: AppTab.search, role: .search) { SearchScreen(model: model) }
        }
        .searchable(text: $model.searchText, prompt: "Messages")
        .environment(\.selectTab) { tab = $0 }
    }
}
