import SwiftUI

/// A card's action button: 36 pt capsule on the control fill with a hairline; the first one is accent filled.
struct ActionButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        ActionLabel(configuration: configuration, primary: primary)
    }
}

/// The accent pill: 48 pt high.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillLabel(configuration: configuration)
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
}

private struct ActionLabel: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(primary ? theme.accentInk : theme.ink)
            .padding(.horizontal, Space.s3 + 2)
            .frame(minHeight: Size.action)
            .background(primary ? theme.accent : theme.controlFill, in: Capsule())
            .overlay { if !primary { Capsule().strokeBorder(theme.hairline, lineWidth: 1) } }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .pressed(configuration.isPressed, in: Capsule())
    }
}

private struct PillLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(theme.accentInk)
            .padding(.horizontal, Space.s5)
            .padding(.vertical, Space.s2)
            .frame(minHeight: Size.target)
            .background(theme.accent, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .pressed(configuration.isPressed, in: Capsule())
    }
}

extension View {
    /// Press feedback: scale .97 over 90 ms, or a wash in place of the scale under Reduce Motion.
    func pressed(_ isPressed: Bool, in shape: some Shape) -> some View {
        modifier(PressFeedback(isPressed: isPressed, shape: shape))
    }
}

private struct PressFeedback<S: Shape>: ViewModifier {
    let isPressed: Bool
    let shape: S
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content.overlay(shape.fill(theme.focus.opacity(isPressed ? 0.07 : 0)))
        } else {
            content
                .scaleEffect(isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.09), value: isPressed)
        }
    }
}
