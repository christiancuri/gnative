@testable import GNDesign
import SwiftUI
import Testing

@Suite("GNDesign")
struct GNDesignTests {
    @Test func moduleName() {
        #expect(GNDesignModule.name == "GNDesign")
    }

    @Test func hexRoundTrip() throws {
        let colour = try #require(GNRGB(hex: "#1d2025"))
        #expect(colour.hex == "#1D2025")
        #expect(GNRGB(hex: "nope") == nil)
        #expect(GNRGB(hex: "#12345") == nil)
    }

    @Test func tokensHaveBothAppearances() {
        #expect(GNToken.allCases.count == 18)
        for token in GNToken.allCases {
            #expect(GNRGB(hex: token.darkHex) != nil, "\(token.name) dark")
            #expect(GNRGB(hex: token.lightHex) != nil, "\(token.name) light")
        }
        #expect(GNToken.bgSurface.darkHex == "#1D2025")
        #expect(GNToken.bgSurface.lightHex == "#F6F7F9")
    }

    @Test func contrastMatchesWCAGReferences() throws {
        let black = try #require(GNRGB(hex: "#000000"))
        let white = try #require(GNRGB(hex: "#FFFFFF"))
        #expect(abs(black.contrast(with: white) - 21) < 0.001)
        #expect(abs(white.contrast(with: white) - 1) < 0.001)
    }

    @Test func counterText() {
        #expect(AccountSpool.counterText(0) == nil)
        #expect(AccountSpool.counterText(-3) == nil)
        #expect(AccountSpool.counterText(1) == "1")
        #expect(AccountSpool.counterText(99) == "99")
        #expect(AccountSpool.counterText(100) == "99+")
    }
}
