import Foundation
@testable import GNCore
import Testing

@Suite("GNCore")
struct GNCoreTests {
    @Test func moduleName() {
        #expect(GNCoreModule.name == "GNCore")
    }
}

@Suite("GNCore: domain model")
struct ModelTests {
    @Test func generatedAccountIDsAreUniqueAndCodable() throws {
        #expect(AccountID.generate() != AccountID.generate())
        let data = try JSONEncoder().encode(AccountID("abc"))
        #expect(try JSONDecoder().decode(AccountID.self, from: data) == AccountID("abc"))
    }

    @Test func inverseSwapsAddAndRemove() {
        let change = OperationChange(messageID: "m", add: ["A"], remove: ["B"])
        #expect(change.inverted == OperationChange(messageID: "m", add: ["B"], remove: ["A"]))
        #expect(change.inverted.inverted == change)
        #expect(OperationChange(messageID: "m").isEmpty)
    }

    @Test func unreadComesFromTheUnreadLabel() {
        let account = AccountID("a")
        let unread = Message(id: "1", accountID: account, threadID: "t", internalDate: Date(), labelIDs: ["INBOX", "UNREAD"])
        let read = Message(id: "2", accountID: account, threadID: "t", internalDate: Date(), labelIDs: ["INBOX"])
        #expect(unread.isUnread && !read.isUnread)
        #expect(MailThread(id: "t", accountID: account, unreadCount: 1).isUnread)
    }

    @Test func modelsRoundTripThroughJSON() throws {
        let message = Message(
            id: "1", accountID: AccountID("a"), threadID: "t", internalDate: Date(timeIntervalSince1970: 5),
            from: EmailAddress(name: "N", email: "n@example.test"), labelIDs: ["INBOX"], attachments: [Attachment(partID: "1")]
        )
        let decoded = try JSONDecoder().decode(Message.self, from: JSONEncoder().encode(message))
        #expect(decoded == message)
    }
}
