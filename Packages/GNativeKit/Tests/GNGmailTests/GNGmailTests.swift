@testable import GNGmail
import Testing

@Suite("GNGmail")
struct GNGmailTests {
    @Test func moduleName() {
        #expect(GNGmailModule.name == "GNGmail")
    }
}
