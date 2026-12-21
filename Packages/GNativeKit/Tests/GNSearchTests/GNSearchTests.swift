@testable import GNSearch
import Testing

@Suite("GNSearch")
struct GNSearchTests {
    @Test func moduleName() {
        #expect(GNSearchModule.name == "GNSearch")
    }
}
