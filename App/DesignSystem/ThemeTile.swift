import SwiftUI

/// A small preview of a theme drawn from its own roles: canvas, two lines, a sheet panel with an accent pill.
struct ThemePreview: View {
    let theme: Theme
    @Environment(\.theme) private var active

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.theme, style: .continuous)
        GeometryReader { proxy in
            let w = proxy.size.width
            VStack(alignment: .leading, spacing: w * 0.06) {
                Capsule().fill(theme.ink).frame(width: w * 0.5, height: 5)
                Capsule().fill(theme.ink2).frame(width: w * 0.32, height: 4)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Capsule().fill(theme.accent).frame(width: w * 0.3, height: 10)
                    Circle().fill(theme.live).frame(width: 10, height: 10)
                    Circle().fill(theme.info).frame(width: 10, height: 10)
                }
                .padding(w * 0.07)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.sheet, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(w * 0.09)
        }
        .frame(height: 70)
        .background(theme.canvas, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(active.trackOff, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// A selectable theme: the preview, its name, and when chosen a ring plus a corner dot, so the choice never rests on colour alone.
struct ThemeTile: View {
    let theme: Theme
    let isSelected: Bool
    let select: @MainActor () -> Void

    @Environment(\.theme) private var active

    var body: some View {
        Button(action: select) {
            VStack(spacing: Space.s2) {
                ThemePreview(theme: theme)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Radius.theme, style: .continuous).strokeBorder(active.focus, lineWidth: 2.5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(active.focusInk)
                                .frame(width: 20, height: 20).background(active.focus, in: Circle())
                                .padding(6).accessibilityHidden(true)
                        }
                    }
                Text(theme.name).font(.caption).foregroundStyle(isSelected ? active.ink : active.ink2)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("theme.\(theme.id)")
    }
}
