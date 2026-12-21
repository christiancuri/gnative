import AppKit
import SwiftUI

/// A per-account colour: one value for the dark theme and one for the light theme.
public struct AccountTint: Hashable, Sendable {
    public var darkHex: String
    public var lightHex: String

    public init(darkHex: String, lightHex: String) {
        self.darkHex = darkHex
        self.lightHex = lightHex
    }

    public func rgb(for scheme: ColorScheme) -> GNRGB {
        GNRGB(hex: scheme == .dark ? darkHex : lightHex) ?? GNRGB(r: 0.5, g: 0.5, b: 0.5)
    }

    /// Dynamic colour, resolved by the appearance it is drawn in.
    public var nsColor: NSColor { NSColor.gnDynamic(dark: rgb(for: .dark), light: rgb(for: .light)) }

    public var color: Color { Color(nsColor: nsColor) }

    /// Compact form kept in the preferences: `#DARK|#LIGHT`.
    var storageValue: String { "\(darkHex)|\(lightHex)" }

    init?(storageValue: String) {
        let parts = storageValue.split(separator: "|").map(String.init)
        guard parts.count == 2, GNRGB(hex: parts[0]) != nil, GNRGB(hex: parts[1]) != nil else { return nil }
        self.init(darkHex: parts[0].uppercased(), lightHex: parts[1].uppercased())
    }
}

/// Contrast rules for account colours (SW-30): the colour is a graphic object on `bg-surface` (3:1)
/// and carries `on-acc` text (4.5:1), in each theme.
public enum AccountContrast {
    public static let objectMinimum = 3.0
    public static let textMinimum = 4.5

    public struct Report: Sendable {
        public var darkObject: Double
        public var darkText: Double
        public var lightObject: Double
        public var lightText: Double

        public var passes: Bool {
            darkObject >= AccountContrast.objectMinimum && lightObject >= AccountContrast.objectMinimum
                && darkText >= AccountContrast.textMinimum && lightText >= AccountContrast.textMinimum
        }
    }

    public static func report(for tint: AccountTint) -> Report {
        let dark = tint.rgb(for: .dark)
        let light = tint.rgb(for: .light)
        return Report(
            darkObject: dark.contrast(with: GNToken.bgSurface.rgb(for: .dark)),
            darkText: dark.contrast(with: GNToken.onAcc.rgb(for: .dark)),
            lightObject: light.contrast(with: GNToken.bgSurface.rgb(for: .light)),
            lightText: light.contrast(with: GNToken.onAcc.rgb(for: .light))
        )
    }

    /// Moves lightness (OKLCH, same hue and chroma) the shortest distance that satisfies both ratios.
    static func fit(_ colour: GNRGB, scheme: ColorScheme) -> GNRGB {
        let surface = GNToken.bgSurface.rgb(for: scheme)
        let onAcc = GNToken.onAcc.rgb(for: scheme)
        func passes(_ candidate: GNRGB) -> Bool {
            candidate.contrast(with: surface) >= objectMinimum && candidate.contrast(with: onAcc) >= textMinimum
        }
        let start = colour.oklch
        let step = 0.002
        for index in 0...500 {
            for direction in [1.0, -1.0] {
                let lightness = start.l + direction * step * Double(index)
                guard lightness > 0, lightness < 1 else { continue }
                let candidate = GNRGB(oklch: GNOKLCH(l: lightness, c: start.c, h: start.h)).quantized
                if passes(candidate) { return candidate }
            }
        }
        return colour.quantized
    }
}

extension AccountTint {
    /// Custom colour: derives the dark and light variants from one picked colour by moving its OKLCH
    /// lightness until both variants pass `AccountContrast`.
    public static func derived(from colour: GNRGB) -> AccountTint {
        AccountTint(
            darkHex: AccountContrast.fit(colour, scheme: .dark).hex,
            lightHex: AccountContrast.fit(colour, scheme: .light).hex
        )
    }

    public static func derived(fromHex hex: String) -> AccountTint? {
        GNRGB(hex: hex).map(derived(from:))
    }
}

/// The 16 account colours of HANDOFF-3 §2.5.
public enum AccountPalette {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let name: String
        public let tint: AccountTint
        public var id: String { name }
    }

    /// Light values that failed the contrast check were darkened (same hue and chroma in OKLCH);
    /// the originals from the design file are kept in `designLightHex` for reference.
    public static let entries: [Entry] = [
        entry("Tomato", dark: "#FF6A4D", light: "#D83B1E"),
        entry("Orange", dark: "#FF9447", light: "#C0570E"),
        entry("Amber", dark: "#F5B83D", light: "#9E6C14"),
        entry("Citron", dark: "#E8CF3A", light: "#8D7315"),
        entry("Lime", dark: "#A8D94A", light: "#518313"),
        entry("Green", dark: "#4FD17A", light: "#13873F"),
        entry("Mint", dark: "#4FD1A1", light: "#128661"),
        entry("Teal", dark: "#3CC8C8", light: "#168383"),
        entry("Sky", dark: "#4DB8F0", light: "#167CB4"),
        entry("Blue", dark: "#5AA2FF", light: "#2671E0"),
        entry("Indigo", dark: "#7C8CFF", light: "#4B58DB"),
        entry("Violet", dark: "#A58BFF", light: "#7350E0"),
        entry("Purple", dark: "#C77DFF", light: "#9A3FDB"),
        entry("Pink", dark: "#F27CB1", light: "#CE3B83"),
        entry("Rose", dark: "#FF6F91", light: "#D9335E"),
        entry("Graphite", dark: "#A3B1C6", light: "#5F6E85"),
    ]

    /// Light values exactly as drawn in the design file, before the contrast adjustment.
    public static let designLightHex: [String: String] = [
        "Tomato": "#E4472A", "Orange": "#D9661A", "Amber": "#B57A00", "Citron": "#B08F00",
        "Lime": "#5F9A0E", "Green": "#1F9A4B", "Mint": "#12936A", "Teal": "#0E8C8C",
        "Sky": "#1487C4", "Blue": "#2671E0", "Indigo": "#4B58DB", "Violet": "#7350E0",
        "Purple": "#9A3FDB", "Pink": "#D03D85", "Rose": "#DB3560", "Graphite": "#5F6E85",
    ]

    private static func entry(_ name: String, dark: String, light: String) -> Entry {
        Entry(name: name, tint: AccountTint(darkHex: dark, lightHex: light))
    }

    /// Palette name of a tint, or `nil` for a custom colour.
    public static func name(of tint: AccountTint) -> String? {
        entries.first { $0.tint == tint }?.name
    }

    /// Palette colours that are not in `used`, in palette order.
    public static func free(excluding used: some Collection<AccountTint>) -> [AccountTint] {
        let taken = Set(used)
        return entries.map(\.tint).filter { !taken.contains($0) }
    }

    /// Colour for a new account: chosen at random among the colours no other account uses; if all 16
    /// are used, at random among all of them. The generator is injectable so tests are deterministic.
    public static func assign(
        excluding used: some Collection<AccountTint>,
        using generator: inout some RandomNumberGenerator
    ) -> AccountTint {
        let pool = free(excluding: used)
        return pool.randomElement(using: &generator) ?? entries.randomElement(using: &generator)?.tint ?? entries[0].tint
    }

    public static func assign(excluding used: some Collection<AccountTint>) -> AccountTint {
        var generator = SystemRandomNumberGenerator()
        return assign(excluding: used, using: &generator)
    }
}
