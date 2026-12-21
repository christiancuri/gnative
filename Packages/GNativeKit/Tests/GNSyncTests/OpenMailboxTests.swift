import Foundation
import GNCore
@testable import GNStore
@testable import GNSync
import Testing

@Suite struct OpenMailboxTests {
    @Test func openingALabelReadsItsFirstPageOnceWhileACycleIsRunningElsewhere() async throws {
        let env = try await Env { $0.prefetch.isEnabled = { false } }
        env.seed(3)
        for index in 0..<30 { env.gmail.addMessage(thread: "s\(index)", id: "m-s\(index)", labels: ["STARRED"], ageSeconds: Int64(index)) }
        await env.sync.syncNow()
        #expect(try await env.store.threads(in: .label(env.id, "STARRED"), limit: 100).threads.isEmpty)

        async let cycle = env.sync.syncNow()
        let page = try await env.sync.openMailbox("STARRED")
        _ = await cycle
        #expect(page?.threadIDs.count == 30)
        #expect(try await env.store.threads(in: .label(env.id, "STARRED"), limit: 100).threads.count == 30)
        #expect(try await env.sync.openMailbox("STARRED") == nil)
        #expect(await env.log.changedThreads.contains("s0"))
    }
}
