@testable import GNWeb
import Testing

@Suite("GNWeb")
struct GNWebTests {
    @Test func moduleName() {
        #expect(GNWebModule.name == "GNWeb")
    }
}
