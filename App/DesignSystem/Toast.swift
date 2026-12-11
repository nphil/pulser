import SwiftUI

/// A brief confirmation ("Copied") above the tab bar.
@MainActor @Observable
final class ToastCenter {
    static let shared = ToastCenter()
    private(set) var text: String?
    private var generation = 0

    func show(_ message: String) {
        text = message
        generation += 1
        let mine = generation
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if mine == generation { text = nil }
        }
    }
}

struct ToastHost: ViewModifier {
    @Environment(\.theme) private var theme
    private let center = ToastCenter.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text = center.text {
                Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    .padding(.horizontal, Space.s4).frame(minHeight: 40)
                    .background(theme.sheet, in: Capsule())
                    .overlay { Capsule().strokeBorder(theme.hairline, lineWidth: 1) }
                    .padding(.bottom, 110)
                    .transition(.opacity)
                    .accessibilityIdentifier("toast")
            }
        }
        .animation(.easeInOut(duration: 0.15), value: center.text)
    }
}

extension View {
    func toastHost() -> some View { modifier(ToastHost()) }
}
