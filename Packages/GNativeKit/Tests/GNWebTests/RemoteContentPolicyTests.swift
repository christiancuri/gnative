import GNCore
@testable import GNWeb
import Testing

@Suite("Remote content policy")
struct RemoteContentPolicyTests {
    @Test func inboxLoadsImages() {
        #expect(RemoteContentPolicy.mode(labelIDs: [SystemLabel.inbox], mailbox: "Inbox", preventRemoteImages: false) == .imagesAllowed)
    }

    @Test func spamLabelBlocks() {
        #expect(RemoteContentPolicy.mode(labelIDs: [SystemLabel.spam], preventRemoteImages: false) == .blocked)
    }

    @Test func spamMailboxNameBlocksWhenLabelsAreUnknown() {
        #expect(RemoteContentPolicy.mode(labelIDs: [], mailbox: "Spam", preventRemoteImages: false) == .blocked)
    }

    @Test func allMailWithSpamLabelBlocks() {
        #expect(RemoteContentPolicy.mode(labelIDs: ["CATEGORY_UPDATES", SystemLabel.spam], mailbox: "All Mail", preventRemoteImages: false) == .blocked)
    }

    @Test func allMailWithoutSpamLoads() {
        #expect(RemoteContentPolicy.mode(labelIDs: ["CATEGORY_UPDATES"], mailbox: "All Mail", preventRemoteImages: false) == .imagesAllowed)
    }

    @Test func preferenceOffBlocksEverywhere() {
        #expect(RemoteContentPolicy.mode(labelIDs: [SystemLabel.inbox], mailbox: "Inbox", preventRemoteImages: true) == .blocked)
        #expect(RemoteContentPolicy.mode(labelIDs: [], mailbox: "All Mail", preventRemoteImages: true) == .blocked)
    }

    @Test func trackersStayBlockedEvenWhenImagesLoad() {
        #expect(ContentRules.lists(for: .imagesAllowed).map(\.id).contains(ContentRules.blockTrackersID))
    }
}
