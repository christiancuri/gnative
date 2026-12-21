import Foundation
import GNCore
@testable import GNStore
@testable import GNSync
import Testing

/// SW-73: a download that stops early still tells the UI its count is over.
@Suite struct ProgressTests {
    @Test func aFailedDownloadEmitsTheEndOfItsCount() async throws {
        let env = try await Env()
        env.seed(4)
        env.gmail.failNext("threads/t1", status: 500, count: 20)
        await #expect(throws: (any Error).self) { try await env.sync.download(threadIDs: ["t0", "t1", "t2", "t3"]) }
        let ends = await env.log.events.compactMap { event -> Bool? in
            if case let .progress(done, total) = event.kind { return done >= total }
            return nil
        }
        #expect(ends.last == true)
    }

    @Test func pagesDownloadAsMetadataAndBodiesComeWhenAConversationOpens() async throws {
        let env = try await Env()
        env.seed(3)
        await env.sync.syncNow()
        let gets = { env.gmail.server.requests.filter { $0.path.contains("/threads/t") } }
        #expect(gets().count == 3)
        #expect(gets().allSatisfy { $0.query.contains("format=metadata") && $0.query.contains("metadataHeaders=From") })
        #expect(try await env.store.body(accountID: env.id, messageID: "m-t0", format: .full) == nil)
        #expect(try await env.inbox().count == 3)

        try await env.sync.loadFullThread(id: "t0")
        let opened = gets().last
        #expect(opened?.path.hasSuffix("/threads/t0") == true && opened?.query.contains("format=full") == true)
        #expect(try await env.store.body(accountID: env.id, messageID: "m-t0", format: .full) != nil)
        // Opened once, stored: opening again costs nothing.
        let count = gets().count
        try await env.sync.loadFullThread(id: "t0")
        #expect(gets().count == count)
    }

    @Test func aThreadWithStoredBodiesIsRefetchedInFullWhenItChanges() async throws {
        let env = try await Env()
        env.seed(1)
        await env.sync.syncNow()
        try await env.sync.loadFullThread(id: "t0")
        try await env.sync.download(threadIDs: ["t0"])
        let last = env.gmail.server.requests.last { $0.path.hasSuffix("/threads/t0") }
        #expect(last?.query.contains("format=full") == true)
    }

    @Test func aCompleteDownloadEmitsTheEndOnce() async throws {
        let env = try await Env()
        env.seed(3)
        try await env.sync.download(threadIDs: ["t0", "t1", "t2"])
        let ends = await env.log.events.filter { $0.kind == .progress(done: 3, total: 3) }
        #expect(ends.count == 1)
    }
}
