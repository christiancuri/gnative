@testable import GNAI
import Testing

@Suite("GNAI")
struct GNAITests {
    @Test func moduleName() {
        #expect(GNAIModule.name == "GNAI")
    }
}
