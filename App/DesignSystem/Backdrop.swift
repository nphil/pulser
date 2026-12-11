import SwiftUI
import UIKit

/// The static backdrop of PLAN 6.4: one image per theme and size, drawn once, cached, never redrawn while scrolling.
/// `tools/check_themes.py` models the same recipe.
@MainActor
final class BackdropCache {
    static let shared = BackdropCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() { cache.countLimit = 6 }

    private static func key(_ theme: Theme, _ size: CGSize) -> NSString {
        "\(theme.id)|\(theme.mode.rawValue)|\(Int(size.width))x\(Int(size.height))" as NSString
    }

    func cached(_ theme: Theme, _ size: CGSize) -> UIImage? { cache.object(forKey: Self.key(theme, size)) }

    func image(_ theme: Theme, _ size: CGSize) async -> UIImage {
        if let hit = cached(theme, size) { return hit }
        let image = await Task.detached(priority: .userInitiated) { SendableImage(Self.render(theme, size)) }.value.image
        cache.setObject(image, forKey: Self.key(theme, size))
        return image
    }

    /// Dark: `deep` pulled 15 % toward the accent, three glows at alpha x strength x 1.9, a veil darkening toward the bottom.
    /// Light: `canvas` pulled 5 % toward the accent, the glows at x 1.25, a soft lift of canvas in the middle.
    nonisolated static func render(_ theme: Theme, _ size: CGSize) -> UIImage {
        let roles = theme.roles, spec = theme.backdrop, dark = theme.mode == .dark
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let w = size.width, h = size.height
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let base = dark ? spec.deep.mixed(toward: roles.accent, by: 0.15) : roles.canvas.mixed(toward: roles.accent, by: 0.05)
            cg.setFillColor(base.withAlpha(1).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            let boost = dark ? 1.9 : 1.25
            // Listed top layer first in the recipe, so painted last.
            for glow in spec.glows.reversed() {
                let alpha = min(1, glow.alpha * spec.strength * boost)
                ellipse(cg, centre: CGPoint(x: glow.x * w, y: glow.y * h), rx: glow.rx * w, ry: glow.ry * h,
                        colour: roles.role(named: glow.colour), alpha: alpha, end: 0.72)
            }
            if dark {
                let deep = spec.deep
                let colours = [deep.withAlpha(0).cgColor, deep.withAlpha(0.16).cgColor, deep.withAlpha(0.55).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 0.45, 1]) {
                    cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: h), options: [])
                }
            } else {
                ellipse(cg, centre: CGPoint(x: w * 0.5, y: h * 0.45), rx: w * 1.2, ry: h * 0.9,
                        colour: roles.canvas, alpha: spec.veil.radial ?? 0.45, end: 0.75)
            }
        }
    }

    private nonisolated static func ellipse(_ cg: CGContext, centre: CGPoint, rx: Double, ry: Double, colour: RGBA, alpha: Double, end: Double) {
        let from = colour.withAlpha(alpha).cgColor, to = colour.withAlpha(0).cgColor
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [from, to] as CFArray, locations: [0, end]) else { return }
        cg.saveGState()
        cg.translateBy(x: centre.x, y: centre.y)
        cg.scaleBy(x: rx, y: ry)
        cg.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        cg.restoreGState()
    }
}

/// UIImage is not Sendable; the image crosses from the drawing task once and is never touched again by the sender.
struct SendableImage: @unchecked Sendable {
    let image: UIImage
    init(_ image: UIImage) { self.image = image }
}

/// The screen's backdrop: the cached image, or the flat canvas under Reduce Transparency and Increase Contrast.
struct BackdropView: View {
    @Environment(\.theme) private var theme
    @State private var shown: UIImage?
    @State private var shownFor = ""

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width.rounded(), height: proxy.size.height.rounded())
            ZStack {
                theme.canvas
                if !theme.flat, let image = shown ?? BackdropCache.shared.cached(theme, size) {
                    Image(uiImage: image).resizable().frame(width: size.width, height: size.height)
                }
            }
            .task(id: "\(theme.id)|\(theme.flat)|\(Int(size.width))x\(Int(size.height))") {
                guard !theme.flat, size.width > 0, size.height > 0 else { return }
                let image = await BackdropCache.shared.image(theme, size)
                shown = image
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// The themed backdrop behind a screen's scroll content.
    func themedBackdrop() -> some View {
        background { BackdropView() }
    }
}
