import AppKit
import Foundation

/// sRGB colour in the 0...1 range with the WCAG and OKLCH maths the design system needs.
public struct GNRGB: Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Parses `#RRGGBB` (the `#` is optional).
    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            r: Double((value >> 16) & 0xFF) / 255,
            g: Double((value >> 8) & 0xFF) / 255,
            b: Double(value & 0xFF) / 255
        )
    }

    /// `#RRGGBB`, upper case.
    public var hex: String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// The same colour after a round trip through 8 bit channels (what is actually drawn).
    public var quantized: GNRGB { GNRGB(hex: hex) ?? self }

    public var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    // MARK: WCAG

    /// WCAG 2 relative luminance.
    public var relativeLuminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG 2 contrast ratio, 1...21, symmetric.
    public func contrast(with other: GNRGB) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    // MARK: OKLCH

    public var oklch: GNOKLCH {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let lr = linear(r)
        let lg = linear(g)
        let lb = linear(b)
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return GNOKLCH(l: lightness, c: (a * a + bb * bb).squareRoot(), h: atan2(bb, a))
    }

    /// Builds a colour from OKLCH; out-of-gamut values lose chroma until they fit.
    public init(oklch: GNOKLCH) {
        func encode(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        var chroma = oklch.c
        for _ in 0..<48 {
            let a = chroma * cos(oklch.h)
            let b = chroma * sin(oklch.h)
            let l = pow(oklch.l + 0.3963377774 * a + 0.2158037573 * b, 3)
            let m = pow(oklch.l - 0.1055613458 * a - 0.0638541728 * b, 3)
            let s = pow(oklch.l - 0.0894841775 * a - 1.2914855480 * b, 3)
            let linear = [
                4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
            ]
            if linear.allSatisfy({ $0 >= -0.0001 && $0 <= 1.0001 }) || chroma < 0.0005 {
                self.init(
                    r: encode(min(max(linear[0], 0), 1)),
                    g: encode(min(max(linear[1], 0), 1)),
                    b: encode(min(max(linear[2], 0), 1))
                )
                return
            }
            chroma *= 0.93
        }
        self.init(r: 0.5, g: 0.5, b: 0.5)
    }
}

/// OKLCH: perceptual lightness (0...1), chroma and hue in radians.
public struct GNOKLCH: Hashable, Sendable {
    public var l: Double
    public var c: Double
    public var h: Double

    public init(l: Double, c: Double, h: Double) {
        self.l = l
        self.c = c
        self.h = h
    }
}
