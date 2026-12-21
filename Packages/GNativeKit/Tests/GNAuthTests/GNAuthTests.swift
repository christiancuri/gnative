@testable import GNAuth
import Testing

@Suite("GNAuth")
struct GNAuthTests {
    @Test func moduleName() {
        #expect(GNAuthModule.name == "GNAuth")
    }
}
