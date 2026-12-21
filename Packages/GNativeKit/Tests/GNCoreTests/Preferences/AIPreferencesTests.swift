import Foundation
@testable import GNCore
import Testing

@Suite("GNCore AI preferences") struct AIPreferencesTests {
    @Test func oldSavedAISettingsStillDecodeAndTheNewOnesRoundTrip() throws {
        let old = Data(#"{"enabled":true,"provider":"codex","model":"m","writingInstructions":"","compatibleBaseURL":""}"#.utf8)
        let decoded = try JSONDecoder().decode(AIPreferences.self, from: old)
        #expect(decoded.speed == .standard && decoded.effort == .default && decoded.provider == .codex)
        var changed = decoded
        changed.speed = .fast
        changed.effort = .xhigh
        let again = try JSONDecoder().decode(AIPreferences.self, from: JSONEncoder().encode(changed))
        #expect(again == changed)
    }
}
