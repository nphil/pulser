import SwiftUI

/// The card of PLAN 6.4: the glass fill, a 1 pt rim lit at the top-left, radius 24 continuous. No blur and no shadow, so a
/// scrolling list of them stays cheap. Unread cards also carry the channel's wash.
struct CardSurface: ViewModifier {
    var tint: ChannelTint?
    var lit = false
    var radius: CGFloat = Radius.card
    /// Width over height of the card, so the rim's light falls at the mock's 165 degrees whatever the shape.
    var aspect: CGFloat = Self.messageAspect

    static let messageAspect: CGFloat = 2.2

    @Environment(\.theme) private var theme
    @Environment(\.channelGlow) private var glow

    /// Where a CSS `linear-gradient(165deg)` starts and ends on a box of this aspect, in unit coordinates.
    private var rimPoints: (UnitPoint, UnitPoint) {
        let sine = 0.2588, cosine = 0.9659
        let length = sine * aspect + cosine
        let x = 0.5 - sine * length / (2 * aspect), y = 0.5 - cosine * length / 2
        return (UnitPoint(x: x, y: y), UnitPoint(x: 1 - x, y: 1 - y))
    }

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
                    LinearGradient(
                        stops: [.init(color: theme.rimTop, location: 0), .init(color: theme.rimMid, location: 0.38), .init(color: theme.rimLow, location: 1)],
                        startPoint: rimPoints.0, endPoint: rimPoints.1),
                    lineWidth: 1)
            }
            .clipShape(shape)
    }
}

extension View {
    func cardSurface(tint: ChannelTint? = nil, lit: Bool = false, radius: CGFloat = Radius.card, aspect: CGFloat = CardSurface.messageAspect) -> some View {
        modifier(CardSurface(tint: tint, lit: lit, radius: radius, aspect: aspect))
    }
}

/// A group card: one card holding rows that are themselves transparent.
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .cardSurface(aspect: 1.2)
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
