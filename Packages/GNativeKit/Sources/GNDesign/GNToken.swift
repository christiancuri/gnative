import AppKit
import SwiftUI

/// The colour tokens of HANDOFF §5, in both appearances.
public enum GNToken: String, CaseIterable, Sendable {
    case bgRail = "bg-rail"
    case bgSide = "bg-side"
    case bgSurface = "bg-surface"
    case bgRaised = "bg-raised"
    case bgInset = "bg-inset"
    case bgHover = "bg-hover"
    case border
    case text
    case text2 = "text-2"
    case text3 = "text-3"
    case accP = "acc-p"
    case accN = "acc-n"
    case accA = "acc-a"
    case onAcc = "on-acc"
    case btn
    case onBtn = "on-btn"
    case danger
    case ok

    /// Name as written in the design file.
    public var name: String { rawValue }

    public var darkHex: String {
        switch self {
        case .bgRail: "#131519"
        case .bgSide: "#181B20"
        case .bgSurface: "#1D2025"
        case .bgRaised: "#262A31"
        case .bgInset: "#16181C"
        case .bgHover: "#2A2F37"
        case .border: "#2F343C"
        case .text: "#EEF0F3"
        case .text2: "#AAB0BA"
        case .text3: "#737A86"
        case .accP: "#FF6A4D"
        case .accN: "#5AA2FF"
        case .accA: "#E8CF3A"
        case .onAcc: "#14161A"
        case .btn: "#EEF0F3"
        case .onBtn: "#14161A"
        case .danger: "#FF6B6B"
        case .ok: "#3DD68C"
        }
    }

    public var lightHex: String {
        switch self {
        case .bgRail: "#DCE0E6"
        case .bgSide: "#E9ECF0"
        case .bgSurface: "#F6F7F9"
        case .bgRaised: "#FFFFFF"
        case .bgInset: "#E6E9EE"
        case .bgHover: "#E3E7EC"
        case .border: "#D3D8DF"
        case .text: "#171A1F"
        case .text2: "#4D5561"
        case .text3: "#7C8491"
        case .accP: "#E4472A"
        case .accN: "#2671E0"
        case .accA: "#B08F00"
        case .onAcc: "#FFFFFF"
        case .btn: "#171A1F"
        case .onBtn: "#FFFFFF"
        case .danger: "#D12F2F"
        case .ok: "#178F55"
        }
    }

    public func hex(for scheme: ColorScheme) -> String { scheme == .dark ? darkHex : lightHex }

    public func rgb(for scheme: ColorScheme) -> GNRGB {
        // The tables above are literals, so parsing cannot fail; the fallback only keeps this total.
        GNRGB(hex: hex(for: scheme)) ?? GNRGB(r: 1, g: 0, b: 1)
    }

    /// Dynamic colour, resolved by the appearance it is drawn in.
    public var nsColor: NSColor {
        NSColor.gnDynamic(dark: rgb(for: .dark), light: rgb(for: .light))
    }

    public var color: Color { Color(nsColor: nsColor) }
}

extension NSColor {
    /// A colour that picks `dark` in Dark Aqua and `light` otherwise.
    static func gnDynamic(dark: GNRGB, light: GNRGB) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark.nsColor : light.nsColor
        }
    }
}
