import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: bodies and blobs")
struct BlobTests {
    private func filesOnDisk(_ store: MailStore) -> Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.blobDirectory.path(percentEncoded: false))) ?? []).count
    }

    @Test func bodiesRoundTripAndReplace() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1)
        let store = fixture.store
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .full) == nil)
        try await store.storeBody(accountID: fixture.accountA.id, messageID: "m1", format: .full, data: Data("v1".utf8))
        try await store.storeBody(accountID: fixture.accountA.id, messageID: "m1", format: .full, data: Data("version two".utf8))
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .full) == Data("version two".utf8))
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .raw) == nil)
        #expect(try await store.blobBytes() == 11)
        #expect(filesOnDisk(store) == 1)
        await #expect(throws: StoreError.notFound("message nope")) {
            try await store.storeBody(accountID: fixture.accountA.id, messageID: "nope", format: .raw, data: Data())
        }
    }

    @Test func attachmentContentIsCachedPerPart() async throws {
        let fixture = try await Fixture()
        let part = Attachment(partID: "2", attachmentID: "att-1", filename: "f.txt", size: 3)
        try await fixture.store.upsertThread(
            accountID: fixture.accountA.id, threadID: "t1", messages: [fixture.message("m1", thread: "t1", day: 1, attachments: [part])]
        )
        try await fixture.store.storeAttachmentData(accountID: fixture.accountA.id, messageID: "m1", partID: "2", data: Data("abc".utf8))
        #expect(try await fixture.store.attachmentData(accountID: fixture.accountA.id, messageID: "m1", partID: "2") == Data("abc".utf8))
        // Re-syncing the message keeps the downloaded content.
        try await fixture.store.upsertThread(
            accountID: fixture.accountA.id, threadID: "t1", messages: [fixture.message("m1", thread: "t1", day: 1, attachments: [part])]
        )
        #expect(try await fixture.store.attachmentData(accountID: fixture.accountA.id, messageID: "m1", partID: "2") != nil)
        await #expect(throws: StoreError.notFound("attachment 9 of m1")) {
            try await fixture.store.storeAttachmentData(accountID: fixture.accountA.id, messageID: "m1", partID: "9", data: Data())
        }
    }

    @Test func evictionIsLeastRecentlyUsedAndKeepsMessages() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        for id in ["m1", "m2", "m3"] {
            try await fixture.put(id, day: 1)
            try await store.storeBody(accountID: fixture.accountA.id, messageID: id, format: .full, data: Data(repeating: 1, count: 100))
        }
        // Reading m1 makes m2 the oldest.
        _ = try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .full)
        #expect(try await store.evictBlobs(maxBytes: 200) == 1)
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m2", format: .full) == nil)
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .full) != nil)
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m3", format: .full) != nil)
        #expect(try await store.blobBytes() == 200)
        #expect(filesOnDisk(store) == 2)
        #expect(try await store.message(accountID: fixture.accountA.id, id: "m2") != nil)
    }

    @Test func removingAccountAndMessagesUnlinksFiles() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await fixture.put("a1", day: 1)
        try await fixture.put("b1", account: fixture.accountB.id, day: 1)
        try await store.storeBody(accountID: fixture.accountA.id, messageID: "a1", format: .raw, data: Data("aaa".utf8))
        try await store.storeBody(accountID: fixture.accountB.id, messageID: "b1", format: .raw, data: Data("bbb".utf8))
        #expect(filesOnDisk(store) == 2)
        try await store.deleteMessages(accountID: fixture.accountA.id, messageIDs: ["a1"])
        #expect(filesOnDisk(store) == 1)
        try await store.removeAccount(id: fixture.accountB.id)
        #expect(filesOnDisk(store) == 0)
        #expect(try await store.blobBytes() == 0)
    }

    @Test func storingABodyNeverScansTheBlobFolder() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await fixture.put("m1", day: 1)
        let orphan = store.blobDirectory.appending(path: "999998")
        try Data("junk".utf8).write(to: orphan)
        try await store.storeBody(accountID: fixture.accountA.id, messageID: "m1", format: .full, data: Data("x".utf8))
        // The scan for leftovers is the full purge's job (eviction, account removal), not every write's.
        #expect(FileManager.default.fileExists(atPath: orphan.path(percentEncoded: false)))
        try await store.purgeBlobTrash()
        #expect(!FileManager.default.fileExists(atPath: orphan.path(percentEncoded: false)))
    }

    @Test func aMissingFileHealsTheRowAndOrphanFilesArePurged() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await fixture.put("m1", day: 1)
        try await store.storeBody(accountID: fixture.accountA.id, messageID: "m1", format: .full, data: Data("x".utf8))
        let orphan = store.blobDirectory.appending(path: "999999")
        try Data("junk".utf8).write(to: orphan)
        try await store.purgeBlobTrash()
        #expect(!FileManager.default.fileExists(atPath: orphan.path(percentEncoded: false)))
        for name in try FileManager.default.contentsOfDirectory(atPath: store.blobDirectory.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: store.blobDirectory.appending(path: name))
        }
        #expect(try await store.body(accountID: fixture.accountA.id, messageID: "m1", format: .full) == nil)
        #expect(try await store.blobBytes() == 0)
    }
}
