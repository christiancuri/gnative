@testable import GNDesign
import SwiftUI
import Testing

@Suite("Account palette")
struct AccountPaletteTests {
    @Test func hasSixteenDistinctColours() {
        #expect(AccountPalette.entries.count == 16)
        #expect(Set(AccountPalette.entries.map(\.name)).count == 16)
        #expect(Set(AccountPalette.entries.map(\.tint)).count == 16)
    }

    @Test func everyPaletteColourPassesContrast() {
        for entry in AccountPalette.entries {
            let report = AccountContrast.report(for: entry.tint)
            #expect(report.darkObject >= 3, "\(entry.name) dark on bg-surface: \(report.darkObject)")
            #expect(report.lightObject >= 3, "\(entry.name) light on bg-surface: \(report.lightObject)")
            #expect(report.darkText >= 4.5, "\(entry.name) on-acc on dark: \(report.darkText)")
            #expect(report.lightText >= 4.5, "\(entry.name) on-acc on light: \(report.lightText)")
        }
    }

    @Test func designValuesAreKeptForReference() {
        #expect(AccountPalette.designLightHex.count == 16)
        for entry in AccountPalette.entries {
            #expect(AccountPalette.designLightHex[entry.name] != nil)
        }
    }

    @Test func oklchRoundTrip() throws {
        for hex in ["#FF6A4D", "#5AA2FF", "#12936A", "#A3B1C6"] {
            let colour = try #require(GNRGB(hex: hex))
            let back = GNRGB(oklch: colour.oklch)
            #expect(back.hex == hex)
        }
    }

    @Test func derivedPairPassesForRandomColours() {
        var generator = SeededGenerator(seed: 42)
        for _ in 0..<300 {
            let colour = GNRGB(
                r: Double.random(in: 0...1, using: &generator),
                g: Double.random(in: 0...1, using: &generator),
                b: Double.random(in: 0...1, using: &generator)
            )
            let tint = AccountTint.derived(from: colour)
            #expect(AccountContrast.report(for: tint).passes, "\(colour.hex) -> \(tint.darkHex) / \(tint.lightHex)")
        }
    }

    @Test func derivedPairForExtremes() throws {
        for hex in ["#000000", "#FFFFFF", "#808080", "#FFFF00", "#0000FF"] {
            let tint = try #require(AccountTint.derived(fromHex: hex))
            #expect(AccountContrast.report(for: tint).passes, "\(hex)")
        }
        #expect(AccountTint.derived(fromHex: "zzz") == nil)
    }

    @Test func derivedPairKeepsPassingColoursClose() throws {
        // A palette colour already passes in its own theme, so the dark variant should be (almost) unchanged.
        let blue = try #require(GNRGB(hex: "#5AA2FF"))
        let tint = AccountTint.derived(from: blue)
        #expect(tint.darkHex == "#5AA2FF")
    }

    @Test func assignmentPicksOnlyAmongFreeColours() {
        let entries = AccountPalette.entries.map(\.tint)
        let used = Array(entries[0..<5]) + [entries[9]]
        let free = Set(AccountPalette.free(excluding: used))
        #expect(free.count == 10)
        var generator = SeededGenerator(seed: 1)
        var picked = Set<AccountTint>()
        for _ in 0..<200 { picked.insert(AccountPalette.assign(excluding: used, using: &generator)) }
        #expect(picked.isSubset(of: free))
        #expect(picked.count > 3)
    }

    @Test func assignmentIsDeterministicWithASeed() {
        var first = SeededGenerator(seed: 99)
        var second = SeededGenerator(seed: 99)
        let one = (0..<10).map { _ in AccountPalette.assign(excluding: [], using: &first) }
        let two = (0..<10).map { _ in AccountPalette.assign(excluding: [], using: &second) }
        #expect(one == two)
    }

    @Test func customColourDoesNotTakeAPaletteSlot() {
        let custom = AccountTint.derived(from: GNRGB(r: 0.3, g: 0.6, b: 0.2))
        #expect(AccountPalette.free(excluding: [custom]).count == 16)
    }

    @Test func assignmentFallsBackToRandomWhenAllUsed() {
        let all = AccountPalette.entries.map(\.tint)
        #expect(AccountPalette.free(excluding: all).isEmpty)
        var generator = SeededGenerator(seed: 7)
        let picked = Set((0..<40).map { _ in AccountPalette.assign(excluding: all, using: &generator) })
        #expect(picked.isSubset(of: Set(all)))
        #expect(picked.count > 1)
    }
}

/// Deterministic SplitMix64 so the random tests are reproducible.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
