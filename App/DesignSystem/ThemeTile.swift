import SwiftUI

/// A small preview of a theme drawn from its own roles, as in the mock: the canvas, a glass card with its edge, an accent bar and a
/// quieter bar.
struct ThemePreview: View {
    let theme: Theme
    @Environment(\.theme) private var active

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.theme, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(theme.glass)
                .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.edge, lineWidth: 1) }
                .frame(height: 28)
                .padding(.horizontal, 9)
                .padding(.top, 10)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Capsule().fill(theme.accent).frame(width: 26, height: 6)
                Capsule().fill(theme.ink2).frame(width: 40, height: 6).opacity(0.5)
            }
            .padding(.leading, 10)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 70)
        .background(theme.canvas, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(active.hairline, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// A selectable theme: the preview, its name, and when chosen an accent ring plus a corner dot, so the choice never rests on colour alone.
struct ThemeTile: View {
    let theme: Theme
    let isSelected: Bool
    let select: @MainActor () -> Void

    @Environment(\.theme) private var active

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                ThemePreview(theme: theme)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Radius.theme, style: .continuous)
                                .stroke(active.accent, lineWidth: 2.5).padding(-1.25)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Circle().fill(active.accent).frame(width: 16, height: 16).padding(6).accessibilityHidden(true)
                        }
                    }
                Text(theme.name).font(.caption.weight(.medium)).foregroundStyle(isSelected ? active.ink : active.ink2)
                    .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("theme.\(theme.id)")
    }
}
