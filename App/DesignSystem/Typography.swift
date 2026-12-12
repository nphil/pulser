import SwiftUI
import UIKit

/// The type scale: Manrope for the large title and the channel name, the system text styles for the rest.
/// Every role scales with the iPhone's text size.
enum TextRole {
    case display, hero, title, headline, body, label, caption, meta
}

extension View {
    func textRole(_ role: TextRole) -> some View {
        modifier(TextRoleModifier(role: role))
    }
}

/// Manrope's cuts. The bundled file is a variable font.
enum Manrope {
    case medium, semiBold, bold

    /// The variable font's weight axis is reached through the weight trait of its family.
    func uiFont(size: CGFloat) -> UIFont {
        // The weight axis ("wght") of the variable font, set directly: the weight trait does not reach it.
        let wght: CGFloat = switch self {
        case .medium: 500
        case .semiBold: 600
        case .bold: 700
        }
        let variation = UIFontDescriptor.AttributeName(rawValue: "NSCTFontVariationAttribute")
        let descriptor = UIFontDescriptor(fontAttributes: [.family: "Manrope", variation: [2003265652: wght]])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// One cut heavier, for the Bold Text setting.
    var bolder: Manrope {
        switch self {
        case .medium: .semiBold
        case .semiBold, .bold: .bold
        }
    }

    /// `base` points at the default text size, scaled as `style` scales and capped at `cap`.
    @MainActor
    static func size(_ base: CGFloat, as style: UIFont.TextStyle, at typeSize: DynamicTypeSize, cap: DynamicTypeSize? = nil) -> CGFloat {
        let capped = cap.map { min(typeSize, $0) } ?? typeSize
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(capped))
        return UIFontMetrics(forTextStyle: style).scaledValue(for: base, compatibleWith: traits)
    }
}

private struct TextRoleModifier: ViewModifier {
    let role: TextRole
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibilityWeight

    @ViewBuilder
    func body(content: Content) -> some View {
        switch role {
        case .display:
            manrope(content, cut: .semiBold, size: Manrope.size(34, as: .largeTitle, at: typeSize, cap: .accessibility3), tracking: -0.025)
        case .hero:
            manrope(content, cut: .semiBold, size: Manrope.size(28, as: .title1, at: typeSize, cap: .accessibility3), tracking: -0.02)
        case .title:
            manrope(content, cut: .semiBold, size: Manrope.size(24, as: .title2, at: typeSize), tracking: -0.01)
        case .headline:
            content.font(.headline)
        case .body:
            content.font(.body)
        case .label:
            content.font(.subheadline.weight(.medium))
        case .caption:
            content.font(.caption)
        case .meta:
            content.font(.footnote.weight(.semibold))
        }
    }

    /// Tracking is in em, so it is multiplied by the scaled size.
    private func manrope(_ content: Content, cut: Manrope, size: CGFloat, tracking: CGFloat) -> some View {
        let face = legibilityWeight == .bold ? cut.bolder : cut
        return content
            .font(Font(face.uiFont(size: size)))
            .tracking(tracking * size)
    }
}
