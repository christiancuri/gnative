import CoreGraphics
import Foundation
@testable import GNCore
import Testing

@Suite("GNCore code HUD placement") struct CodeHUDPlacementTests {
    // Menu bar on top (25 pt) and a Dock at the bottom (70 pt) of a 1440 x 900 screen.
    private let visible = CGRect(x: 0, y: 70, width: 1440, height: 805)
    private let size = CGSize(width: 372, height: 92)

    private func origin(_ position: CodeHUDPosition, _ offset: Double = 120) -> CGPoint {
        CodeHUDPlacement.origin(visibleFrame: visible, size: size, position: position, offset: offset)
    }

    @Test func bottomCenterIsCenteredAndRaisedAboveTheVisibleFrameBottom() {
        #expect(origin(.bottomCenter) == CGPoint(x: 534, y: 190))
    }

    @Test func theOtherPositionsUseTheirEdges() {
        #expect(origin(.topCenter) == CGPoint(x: 534, y: 875 - 92 - 120))
        #expect(origin(.topRight) == CGPoint(x: 1440 - 372 - 16, y: 875 - 92 - 120))
        #expect(origin(.bottomRight) == CGPoint(x: 1440 - 372 - 16, y: 190))
    }

    @Test func theOffsetMovesItAndIsClamped() {
        #expect(origin(.bottomCenter, 300).y == 370)
        #expect(origin(.bottomCenter, 0).y == 110)
        #expect(origin(.bottomCenter, 9_999).y == 370)
    }

    @Test func aScreenNotAtTheOriginIsRespected() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let point = CodeHUDPlacement.origin(visibleFrame: second, size: size, position: .bottomCenter, offset: 120)
        #expect(point == CGPoint(x: 1440 + 960 - 186, y: -80))
    }

    @Test func oldSavedGeneralSettingsDecodeToBottomCenter() throws {
        let old = Data(#"{"showLoginCodeHUD":false,"hideDockIcon":true}"#.utf8)
        let decoded = try JSONDecoder().decode(GeneralPreferences.self, from: old)
        #expect(decoded.codeHUDPosition == .bottomCenter && decoded.codeHUDOffset == 120)
        #expect(!decoded.showLoginCodeHUD && decoded.hideDockIcon && decoded.showDockBadge)
        var changed = decoded
        changed.codeHUDPosition = .topRight
        changed.codeHUDOffset = 60
        #expect(try JSONDecoder().decode(GeneralPreferences.self, from: JSONEncoder().encode(changed)) == changed)
    }
}
