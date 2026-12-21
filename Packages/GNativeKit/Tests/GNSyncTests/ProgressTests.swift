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

    @Test func aCompleteDownloadEmitsTheEndOnce() async throws {
        let env = try await Env()
        env.seed(3)
        try await env.sync.download(threadIDs: ["t0", "t1", "t2"])
        let ends = await env.log.events.filter { $0.kind == .progress(done: 3, total: 3) }
        #expect(ends.count == 1)
    }
}
