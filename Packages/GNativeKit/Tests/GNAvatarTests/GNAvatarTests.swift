@testable import GNAvatar
import Testing

@Suite("GNAvatar")
struct GNAvatarTests {
    @Test func moduleName() {
        #expect(GNAvatarModule.name == "GNAvatar")
    }
}
