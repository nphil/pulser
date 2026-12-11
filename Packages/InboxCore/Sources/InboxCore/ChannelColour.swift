import Foundation

/// The 12 named channel hues resolved for a theme mode: fixed OKLCH lightness per mode, chroma lowered until the colour fits sRGB.
/// Lightness is chosen so the glyph (this colour) meets 3:1 on its own tile in both modes. `tools/check_themes.py` holds the
/// same maths (`channel_rgb`) and checks text over the strongest wash; `ChannelColourTests` pins the two together.
public enum ChannelColour {
    /// OKLCH hue angle of each hue, in `Hue.names` order.
    static let angles: [Double] = [32, 55, 80, 118, 148, 180, 207, 240, 268, 298, 335, 5]
    static let chroma = 0.13

    public static func lightness(dark: Bool) -> Double { dark ? 0.80 : 0.46 }

    /// sRGB, gamma encoded, 0...1.
    public static func rgb(index: Int, dark: Bool) -> (r: Double, g: Double, b: Double) {
        let hue = angles[((index % Hue.count) + Hue.count) % Hue.count]
        let l = lightness(dark: dark)
        var c = chroma
        if !fits(l, c, hue) {
            var lo = 0.0, hi = chroma
            for _ in 0..<24 {
                let mid = (lo + hi) / 2
                if fits(l, mid, hue) { lo = mid } else { hi = mid }
            }
            c = lo
        }
        let v = linear(l, c, hue)
        return (encode(v.0), encode(v.1), encode(v.2))
    }

    public static func hex(index: Int, dark: Bool) -> String {
        let c = rgb(index: index, dark: dark)
        func byte(_ v: Double) -> Int { min(255, max(0, Int((v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }

    private static func fits(_ l: Double, _ c: Double, _ h: Double) -> Bool {
        let v = linear(l, c, h)
        return [v.0, v.1, v.2].allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 }
    }

    private static func linear(_ l: Double, _ c: Double, _ h: Double) -> (Double, Double, Double) {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let l1 = l + 0.3963377774 * a + 0.2158037573 * b
        let m1 = l - 0.1055613458 * a - 0.0638541728 * b
        let s1 = l - 0.0894841775 * a - 1.2914855480 * b
        let x = l1 * l1 * l1, y = m1 * m1 * m1, z = s1 * s1 * s1
        return (4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
                -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
                -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z)
    }

    private static func encode(_ v: Double) -> Double {
        let c = min(1, max(0, v))
        return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
    }
}
