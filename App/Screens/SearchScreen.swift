import InboxCore
import InboxStore
import SwiftUI

/// Search across every message. The field lives in the search tab of the tab bar.
struct SearchScreen: View {
    @Bindable var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var cards: [CardModel] = []
    @State private var message: MessageRef?

    var body: some View {
        NavigationStack {
            ScrollView {
                if model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    EmptyState(title: "Search messages", message: "Titles, text and channel names.", systemImage: "magnifyingglass", identifier: "search.hint")
                } else if model.searchResults?.isEmpty == true {
                    EmptyState(title: "No results", message: "Nothing matches “\(model.searchText)”.", systemImage: "magnifyingglass", identifier: "search.empty")
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(cards) { card in
                            MessageCard(
                                model: card, open: { message = MessageRef(id: card.id) }, run: { CardActions.run($0, openURL: openURL) },
                                toggleMore: { _ in })
                                .equatable()
                        }
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.bottom, Space.s5)
                }
            }
            .themedBackdrop()
            .scrollTelemetry("Search")
            .navigationTitle("Search")
            .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Messages")
            .sheet(item: $message) { MessageSheet(model: model, id: $0.id).themedSheet() }
            .task(id: model.searchResults?.map(\.id)) { await build() }
        }
    }

    private func build() async {
        guard let rows = model.searchResults else { cards = []; return }
        let store = model.store, now = InboxStore.now()
        cards = await Task.detached(priority: .userInitiated) {
            rows.map { InboxModels.card($0, store: store, stacked: false, now: now) }
        }.value
    }
}
