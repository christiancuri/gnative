@testable import GNSync
import Testing

@Suite("GNSync")
struct GNSyncTests {
    @Test func moduleName() {
        #expect(GNSyncModule.name == "GNSync")
    }
}
