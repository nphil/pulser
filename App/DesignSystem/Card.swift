import SwiftUI

/// The card of PLAN 6.4: the glass fill, a 1 pt rim lit at the top-left, radius 24 continuous. No blur and no shadow, so a
/// scrolling list of them stays cheap. Unread cards also carry the channel's wash.
struct CardSurface: ViewModifier {
    var tint: ChannelTint?
    var lit = false
    var radius: CGFloat = Radius.card

    @Environment(\.theme) private var theme
    @Environment(\.channelGlow) private var glow

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(theme.cardFill)
                    if lit, glow, !theme.flat, let tint {
                        shape.fill(
                            EllipticalGradient(
                                stops: [.init(color: tint.wash, location: 0), .init(color: tint.wash.opacity(0), location: 0.68)],
                                center: UnitPoint(x: -0.1, y: 0.18), startRadiusFraction: 0, endRadiusFraction: 1.1))
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [theme.rimTop, theme.rimMid, theme.rimLow], startPoint: UnitPoint(x: 0.2, y: 0), endPoint: UnitPoint(x: 0.8, y: 1)),
                    lineWidth: 1)
            }
            .clipShape(shape)
    }
}

extension View {
    func cardSurface(tint: ChannelTint? = nil, lit: Bool = false, radius: CGFloat = Radius.card) -> some View {
        modifier(CardSurface(tint: tint, lit: lit, radius: radius))
    }
}

/// The two slivers under a bundle's first card.
struct StackSlivers: View {
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22, style: .continuous)
        ZStack(alignment: .bottom) {
            shape.fill(theme.cardFill).opacity(0.55).frame(height: 30).padding(.horizontal, 22)
            shape.fill(theme.cardFill).opacity(0.85).frame(height: 30).padding(.horizontal, 10).padding(.bottom, 7)
        }
        .accessibilityHidden(true)
    }
}

/// A group card: one card holding rows that are themselves transparent.
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .cardSurface()
    }
}

/// The hairline between two rows of a group card, starting after the icon.
struct RowRule: View {
    @Environment(\.theme) private var theme
    var leading: CGFloat = 66

    var body: some View {
        Rectangle().fill(theme.hairline).frame(height: 1).padding(.leading, leading).padding(.trailing, Space.s4)
            .accessibilityHidden(true)
    }
}

/// A recessed field or control track.
struct WellSurface: ViewModifier {
    var radius: CGFloat = Radius.control
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .background(theme.well, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1) }
    }
}

extension View {
    func wellSurface(radius: CGFloat = Radius.control) -> some View { modifier(WellSurface(radius: radius)) }
}

/// The soft wash a channel's page carries from its top edge.
struct ChannelPageWash: View {
    let hue: Int
    @Environment(\.theme) private var theme
    @Environment(\.channelGlow) private var glow

    var body: some View {
        if glow, !theme.flat {
            EllipticalGradient(
                stops: [.init(color: theme.tint(hue).pageWash, location: 0), .init(color: theme.tint(hue).pageWash.opacity(0), location: 1)],
                center: UnitPoint(x: 0.5, y: 0), startRadiusFraction: 0, endRadiusFraction: 0.9)
                .frame(height: 420)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
