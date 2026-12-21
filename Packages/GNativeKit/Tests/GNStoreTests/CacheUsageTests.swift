import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: cache usage per account")
struct CacheUsageTests {
    @Test func blobsAndRowsAreCountedPerAccount() async throws {
        let fixture = try await Fixture()
        try await fixture.put("a1", day: 1)
        try await fixture.put("b1", account: fixture.accountB.id, day: 1)
        try await fixture.store.storeBody(accountID: fixture.accountA.id, messageID: "a1", format: .full, data: Data(count: 1_000))
        try await fixture.store.storeBody(accountID: fixture.accountB.id, messageID: "b1", format: .full, data: Data(count: 250))

        let usage = try await fixture.store.cacheUsage()
        #expect(usage.map(\.accountID) == [fixture.accountA.id, fixture.accountB.id])
        #expect(usage[0].blobBytes == 1_000)
        #expect(usage[1].blobBytes == 250)
        #expect(usage[0].databaseBytes > 0 && usage[1].databaseBytes > 0)
        #expect(usage[0].totalBytes == usage[0].blobBytes + usage[0].databaseBytes)
        #expect(try await fixture.store.cacheUsage(accountID: fixture.accountA.id) == usage[0])
        #expect(usage[0].blobBytes + usage[1].blobBytes == (try await fixture.store.blobBytes()))
    }

    @Test func anEmptyAccountUsesNothingAndRemovingAnAccountClearsIt() async throws {
        let fixture = try await Fixture()
        let empty = try await fixture.store.cacheUsage(accountID: fixture.accountB.id)
        #expect(empty.blobBytes == 0 && empty.databaseBytes == 0)
        try await fixture.put("a1", day: 1)
        try await fixture.store.storeBody(accountID: fixture.accountA.id, messageID: "a1", format: .full, data: Data(count: 10))
        try await fixture.store.removeAccount(id: fixture.accountA.id)
        #expect(try await fixture.store.cacheUsage().map(\.accountID) == [fixture.accountB.id])
        #expect(try await fixture.store.blobBytes() == 0)
    }
}
