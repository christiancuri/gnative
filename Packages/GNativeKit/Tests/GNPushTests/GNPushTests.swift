@testable import GNPush
import Testing

@Suite("GNPush")
struct GNPushTests {
    @Test func moduleName() {
        #expect(GNPushModule.name == "GNPush")
    }
}
