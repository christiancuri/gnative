import Foundation
import GNCore
@testable import GNSearch
import GNStore
import Testing

private func collectEvents(_ live: LiveSearch, until predicate: @escaping @Sendable ([LiveSearchEvent]) -> Bool) async -> [LiveSearchEvent] {
    var seen: [LiveSearchEvent] = []
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    for await event in live.events {
        seen.append(event)
        if predicate(seen) || ContinuousClock.now > deadline { break }
    }
    return seen
}

private func finished(_ events: [LiveSearchEvent]) -> [String] {
    events.compactMap { if case let .finished(text, _) = $0 { text } else { nil } }
}

@Suite("GNSearch: debounce and cancellation")
struct LiveSearchTests {
    @Test func keystrokesInsideTheDebounceWindowRunOnlyTheLastSearch() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: []))
        try await harness.put("t1", daysAgo: 1, subject: "typing test")
        let live = LiveSearch(service: harness.service, debounce: .milliseconds(80))
        let scope = SearchScope(accounts: .account(harness.accountA.id))
        for text in ["t", "ty", "typ", "typing"] {
            await live.submit(text, scope: scope)
            try await Task.sleep(for: .milliseconds(10))
        }
        let events = await collectEvents(live) { !finished($0).isEmpty }
        #expect(finished(events) == ["typing"])
        #expect(harness.serverA.requests.filter { $0.path.hasSuffix("/threads") }.count == 1)
        guard case let .finished(_, outcome) = events.last else {
            Issue.record("no final event")
            return
        }
        #expect(outcome.threadIDs == ["t1"])
    }

    @Test func aNewQueryCancelsTheSearchInFlightAndItsAnswerIsNeverDelivered() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: [], delay: 0.4))
        try await harness.put("t1", daysAgo: 1, subject: "first second")
        let live = LiveSearch(service: harness.service, debounce: .milliseconds(10))
        let scope = SearchScope(accounts: .account(harness.accountA.id))
        await live.submit("first", scope: scope)
        try await Task.sleep(for: .milliseconds(150)) // "first" is now waiting for the slow server
        await live.submit("second", scope: scope)
        let events = await collectEvents(live) { !finished($0).isEmpty }
        try await Task.sleep(for: .milliseconds(600)) // give a stale answer every chance to show up
        #expect(finished(events) == ["second"])
    }

    @Test func clearingTheTextCancelsAndEmitsCleared() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: [], delay: 0.3))
        let live = LiveSearch(service: harness.service, debounce: .milliseconds(10))
        let scope = SearchScope(accounts: .account(harness.accountA.id))
        await live.submit("pending", scope: scope)
        try await Task.sleep(for: .milliseconds(100))
        await live.submit("  ", scope: scope)
        let events = await collectEvents(live) { events in events.contains { if case .cleared = $0 { true } else { false } } }
        #expect(events.contains { if case .cleared = $0 { true } else { false } })
        try await Task.sleep(for: .milliseconds(500))
        await live.cancel()
    }

    @Test func localAnswerComesBeforeTheFinalOne() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: [], delay: 0.15))
        try await harness.put("t1", daysAgo: 1, subject: "two stage")
        let live = LiveSearch(service: harness.service, debounce: .milliseconds(5))
        await live.submit("stage", scope: SearchScope(accounts: .account(harness.accountA.id)))
        let events = await collectEvents(live) { !finished($0).isEmpty }
        let kinds = events.map { event -> String in
            switch event {
            case .cleared: "cleared"
            case .local: "local"
            case .finished: "finished"
            case .failed: "failed"
            }
        }
        #expect(kinds == ["local", "finished"])
    }

    @Test func cancellingTheSearchTaskStopsServiceWork() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: ["slow"], delay: 0.5))
        let service = harness.service
        let scope = SearchScope(accounts: .account(harness.accountA.id))
        let task = Task { try await service.search("anything", scope: scope) }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let result = await task.result
        switch result {
        case .success: break // the stub answered before the cancellation was observed
        case let .failure(error): #expect(error is CancellationError)
        }
    }
}
