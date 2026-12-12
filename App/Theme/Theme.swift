import InboxCore
import SwiftUI
import UIKit

/// A colour as themes.json stores it: sRGB components and alpha, each 0–1.
struct RGBA: Equatable, Sendable, Decodable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `#RRGGBB` or `#RRGGBBAA`.
    init?(hex: String) {
        guard hex.hasPrefix("#") else { return nil }
        let digits = hex.dropFirst()
        guard digits.count == 6 || digits.count == 8, let raw = UInt32(digits, radix: 16) else { return nil }
        let value = digits.count == 6 ? raw << 8 | 0xFF : raw
        self.init(
            red: Double(value >> 24 & 0xFF) / 255,
            green: Double(value >> 16 & 0xFF) / 255,
            blue: Double(value >> 8 & 0xFF) / 255,
            alpha: Double(value & 0xFF) / 255
        )
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let hex = try container.decode(String.self)
        guard let value = RGBA(hex: hex) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(hex) is not #RRGGBB or #RRGGBBAA")
        }
        self = value
    }

    static let white = RGBA(red: 1, green: 1, blue: 1, alpha: 1)
    static let black = RGBA(red: 0, green: 0, blue: 0, alpha: 1)

    func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// This colour laid over an opaque `base`: what the eye actually sees.
    func over(_ base: RGBA) -> RGBA {
        RGBA(
            red: red * alpha + base.red * (1 - alpha),
            green: green * alpha + base.green * (1 - alpha),
            blue: blue * alpha + base.blue * (1 - alpha),
            alpha: 1
        )
    }

    /// `fraction` of the way to `other`, mixed in sRGB as check_themes.py does.
    func mixed(toward other: RGBA, by fraction: Double) -> RGBA {
        RGBA(
            red: red + (other.red - red) * fraction,
            green: green + (other.green - green) * fraction,
            blue: blue + (other.blue - blue) * fraction,
            alpha: alpha + (other.alpha - alpha) * fraction
        )
    }

    /// WCAG 2 contrast ratio between two opaque colours.
    func contrast(with other: RGBA) -> Double {
        let (lighter, darker) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: alpha) }
    var cgColor: CGColor { uiColor.cgColor }
}

/// Lucent's 20 colour roles, named as in themes.json.
struct ThemeRoles: Equatable, Sendable, Decodable {
    var canvas, sheet, scrim, glass, glassRaised, edge, edgeRaised: RGBA
    var ink, ink2, ink3, focus, focusInk, trackOff, accent, accentInk: RGBA
    var positive, warning, danger, info, live: RGBA

    func role(named name: String) -> RGBA {
        switch name {
        case "accent": accent
        case "live": live
        case "info": info
        case "positive": positive
        case "warning": warning
        case "danger": danger
        default: accent
        }
    }
}

/// The static backdrop recipe of themes.json (PLAN 6.4). `tools/check_themes.py` models the same recipe.
struct BackdropSpec: Equatable, Sendable, Decodable {
    struct Glow: Equatable, Sendable, Decodable {
        let colour: String
        let x: Double
        let y: Double
        let rx: Double
        let ry: Double
        let alpha: Double
    }

    struct Veil: Equatable, Sendable, Decodable {
        let top: Double?
        let mid: Double?
        let bottom: Double?
        let radial: Double?
    }

    let deep: RGBA
    let glows: [Glow]
    let veil: Veil
    /// 0...1; the gate lowers it where a theme's glows would cost text contrast.
    let strength: Double
}

enum ThemeMode: String, CaseIterable, Identifiable, Sendable, Decodable {
    case light, dark

    init(_ scheme: ColorScheme) {
        self = scheme == .dark ? .dark : .light
    }

    var id: Self { self }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
    var title: String { self == .dark ? "Dark" : "Light" }
}

/// What one of the 12 channel hues looks like in a theme: the glyph colour, the tile behind it, and the two washes.
struct ChannelTint: Equatable, Sendable {
    let colour: Color
    let tile: Color
    let wash: Color
    let pageWash: Color
}

/// One theme, with its roles resolved to colours once so views never build them per frame.
struct Theme: Identifiable, Equatable, Sendable {
    // Shared with tools/check_themes.py; change both together.
    static let pillFill = 0.14
    static let lightCardFill = 0.62
    static let washDark = 0.36, washLight = 0.24
    static let tileDark = 0.19, tileLight = 0.16
    static let pageWashDark = 0.16, pageWashLight = 0.10

    let id: String
    let name: String
    let mode: ThemeMode
    let roles: ThemeRoles
    let backdrop: BackdropSpec
    /// Set by `adjusted` under Increase Contrast: rims and rules use the raised edge.
    let highContrast: Bool
    /// Increase Contrast or Reduce Transparency: opaque fills, no channel wash, no backdrop glows.
    let flat: Bool

    let canvas: Color
    let sheet: Color
    let scrim: Color
    let glass: Color
    let glassRaised: Color
    let edge: Color
    let edgeRaised: Color
    let ink: Color
    let ink2: Color
    let ink3: Color
    let focus: Color
    let focusInk: Color
    let trackOff: Color
    let accent: Color
    let accentInk: Color
    let positive: Color
    let warning: Color
    let danger: Color
    let info: Color
    let live: Color
    /// The accent where it is text (tab labels, links, text buttons); fills and large glyphs use `accent`.
    let accentText: Color
    /// Card fill: the glass role; light themes raise it to a firmer fill because they carry no shadow.
    let cardFill: Color
    /// A control's resting fill (secondary buttons, count pills) and a recessed field.
    let controlFill: Color
    let well: Color
    /// The chosen segment of a segmented control: a light veil over the well, as in the mock.
    let segmentRaised: Color
    let hairline: Color
    let rimTop: Color
    let rimMid: Color
    let rimLow: Color
    let dangerText: Color
    let warningText: Color
    let dangerFill: Color
    let warningFill: Color
    /// The ring that separates a corner dot from its tile.
    let dotRing: Color
    /// The 12 channel hues.
    let tints: [ChannelTint]

    init(id: String, name: String, mode: ThemeMode, roles: ThemeRoles, backdrop: BackdropSpec, highContrast: Bool = false, flat: Bool = false) {
        self.id = id
        self.name = name
        self.mode = mode
        self.roles = roles
        self.backdrop = backdrop
        self.highContrast = highContrast
        self.flat = flat
        canvas = roles.canvas.color
        sheet = roles.sheet.color
        scrim = roles.scrim.color
        glass = roles.glass.color
        glassRaised = roles.glassRaised.color
        edge = roles.edge.color
        edgeRaised = roles.edgeRaised.color
        ink = roles.ink.color
        ink2 = roles.ink2.color
        ink3 = roles.ink3.color
        focus = roles.focus.color
        focusInk = roles.focusInk.color
        trackOff = roles.trackOff.color
        accent = roles.accent.color
        accentInk = roles.accentInk.color
        positive = roles.positive.color
        warning = roles.warning.color
        danger = roles.danger.color
        info = roles.info.color
        live = roles.live.color
        accentText = Self.accentText(roles).color

        let dark = mode == .dark
        let ink = roles.ink
        cardFill = dark ? roles.glass.color : roles.glass.withAlpha(max(roles.glass.alpha, Self.lightCardFill)).color
        controlFill = (dark ? RGBA.white.withAlpha(0.10) : ink.withAlpha(0.06)).color
        segmentRaised = (dark ? RGBA.white.withAlpha(0.13) : RGBA.white.withAlpha(0.95)).color
        well = (dark ? RGBA.black.withAlpha(0.26) : ink.withAlpha(0.055)).color
        hairline = (highContrast ? roles.edge : (dark ? RGBA.white.withAlpha(0.075) : ink.withAlpha(0.08))).color
        if highContrast {
            rimTop = roles.edgeRaised.color
            rimMid = roles.edgeRaised.color
            rimLow = roles.edgeRaised.color
        } else if dark {
            rimTop = roles.accent.mixed(toward: .white, by: 0.35).withAlpha(0.50).color
            rimMid = RGBA.white.withAlpha(0.07).color
            rimLow = RGBA.white.withAlpha(0.03).color
        } else {
            rimTop = RGBA.white.color
            rimMid = RGBA.white.withAlpha(0.75).color
            rimLow = ink.withAlpha(0.06).color
        }
        let ground = roles.canvas
        let card = (dark ? roles.glass : roles.glass.withAlpha(max(roles.glass.alpha, Self.lightCardFill))).over(ground)
        dangerText = Self.readable(roles.danger, fillAlpha: Self.pillFill, on: card, ink: ink).color
        warningText = Self.readable(roles.warning, fillAlpha: Self.pillFill, on: card, ink: ink).color
        dangerFill = roles.danger.withAlpha(Self.pillFill).color
        warningFill = roles.warning.withAlpha(Self.pillFill).color
        dotRing = (dark ? roles.canvas.mixed(toward: .black, by: 0.15) : RGBA.white).color

        let scale = Self.washScale(strength: backdrop.strength)
        tints = (0..<Hue.count).map { index in
            let c = ChannelColour.rgb(index: index, dark: dark)
            let base = RGBA(red: c.r, green: c.g, blue: c.b, alpha: 1)
            return ChannelTint(
                colour: base.color,
                tile: base.withAlpha(dark ? Self.tileDark : Self.tileLight).color,
                wash: base.withAlpha((dark ? Self.washDark : Self.washLight) * scale).color,
                pageWash: base.withAlpha((dark ? Self.pageWashDark : Self.pageWashLight) * scale).color)
        }
    }

    /// Stronger backdrops keep the full wash, weaker ones a thinner one (the gate checks the result).
    static func washScale(strength: Double) -> Double { max(0.25, min(1.0, strength / 0.6)) }

    static func == (lhs: Theme, rhs: Theme) -> Bool {
        lhs.id == rhs.id && lhs.roles == rhs.roles && lhs.highContrast == rhs.highContrast && lhs.flat == rhs.flat
    }

    func tint(_ hue: Int) -> ChannelTint {
        tints[((hue % Hue.count) + Hue.count) % Hue.count]
    }

    /// The theme under the iPhone's Increase Contrast and Reduce Transparency settings:
    /// translucent fills become opaque composites over canvas; Increase Contrast also promotes ink2 to
    /// ink and raises the edges to 3:1. No extra palettes.
    func adjusted(increaseContrast: Bool, reduceTransparency: Bool) -> Theme {
        guard increaseContrast || reduceTransparency else { return self }
        var adjusted = roles
        adjusted.sheet = roles.sheet.over(roles.canvas)
        adjusted.glass = roles.glass.over(roles.canvas)
        adjusted.glassRaised = roles.glassRaised.over(roles.canvas)
        if increaseContrast {
            adjusted.ink2 = roles.ink
            adjusted.edge = Self.rim(roles.edge, roles: roles)
            adjusted.edgeRaised = Self.rim(roles.edgeRaised, roles: roles)
        }
        return Theme(id: id, name: name, mode: mode, roles: adjusted, backdrop: backdrop, highContrast: increaseContrast, flat: true)
    }

    /// The accent itself when it reads at 4.5:1 on canvas, otherwise mixed toward ink in 5% steps until it does.
    private static func accentText(_ roles: ThemeRoles) -> RGBA {
        for step in 0...20 {
            let candidate = roles.accent.mixed(toward: roles.ink, by: Double(step) * 0.05)
            if candidate.over(roles.canvas).contrast(with: roles.canvas) >= 4.5 { return candidate }
        }
        return roles.ink
    }

    /// A tone as small text on its own pill fill: the tone, else mixed toward ink until it reads at 4.5:1.
    private static func readable(_ tone: RGBA, fillAlpha: Double, on card: RGBA, ink: RGBA) -> RGBA {
        let fill = tone.withAlpha(fillAlpha).over(card)
        for step in 0...20 {
            let candidate = tone.mixed(toward: ink, by: Double(step) * 0.05).withAlpha(1)
            if candidate.contrast(with: fill) >= 4.5 { return candidate }
        }
        return ink.withAlpha(1)
    }

    /// An edge raised to 3:1 on canvas: its own colour at a higher alpha where that gets there (the
    /// dark themes' white rims), otherwise an ink rim (a white rim on a light canvas never reaches 3:1).
    private static func rim(_ edge: RGBA, roles: ThemeRoles) -> RGBA {
        raised(edge, on: roles.canvas) ?? raised(roles.ink.withAlpha(0), on: roles.canvas) ?? roles.ink
    }

    private static func raised(_ colour: RGBA, on canvas: RGBA) -> RGBA? {
        for step in 0...20 {
            let candidate = colour.withAlpha(min(1, colour.alpha + Double(step) * 0.05))
            if candidate.over(canvas).contrast(with: canvas) >= 3 { return candidate }
        }
        return nil
    }
}

extension EnvironmentValues {
    /// The theme every view draws with, already adjusted for the accessibility settings.
    @Entry var theme: Theme = ThemeCatalog.bundled.defaultDark
    /// "Channel glow on cards" (Appearance › Look).
    @Entry var channelGlow: Bool = true
}
