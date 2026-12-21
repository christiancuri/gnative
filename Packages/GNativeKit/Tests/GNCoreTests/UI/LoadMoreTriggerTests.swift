import GNCore
import Testing

@Suite struct LoadMoreTriggerTests {
    @Test func firesWhenTheLastRowsAreVisible() {
        #expect(LoadMoreTrigger.shouldLoad(lastVisibleRow: 99, rowCount: 100))
        #expect(LoadMoreTrigger.shouldLoad(lastVisibleRow: 92, rowCount: 100))
    }

    @Test func staysQuietFarFromTheEnd() {
        #expect(!LoadMoreTrigger.shouldLoad(lastVisibleRow: 40, rowCount: 100))
        #expect(!LoadMoreTrigger.shouldLoad(lastVisibleRow: 91, rowCount: 100))
    }

    @Test func aShortListAskForMoreAndAnEmptyOneDoesNot() {
        #expect(LoadMoreTrigger.shouldLoad(lastVisibleRow: 11, rowCount: 12))
        #expect(!LoadMoreTrigger.shouldLoad(lastVisibleRow: nil, rowCount: 0))
        #expect(!LoadMoreTrigger.shouldLoad(lastVisibleRow: nil, rowCount: 50))
    }
}
