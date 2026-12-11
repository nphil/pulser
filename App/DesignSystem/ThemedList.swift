import SwiftUI

extension View {
    /// A list on the themed backdrop: system inset-grouped, rows 56 pt minimum, system chrome left alone.
    func themedList(_ theme: Theme) -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .themedBackdrop()
            .foregroundStyle(theme.ink, theme.ink2)
            .environment(\.defaultMinListRowHeight, Size.rowMin)
    }

    /// A card-filled row of a themed list.
    func cardRow() -> some View { modifier(CardRowBackground()) }

    /// The scheme a sheet forces (none while matching the iPhone). It reaches only the nearest presentation.
    func themedSheet() -> some View { modifier(ThemedSheet()) }
}

private struct CardRowBackground: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.listRowBackground(theme.cardFill).listRowSeparatorTint(theme.hairline)
    }
}

private struct ThemedSheet: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(ThemeStore.self) private var store
    func body(content: Content) -> some View {
        content
            .preferredColorScheme(store.presentationScheme(for: theme))
            .tint(theme.accentText)
            .foregroundStyle(theme.ink, theme.ink2)
    }
}
