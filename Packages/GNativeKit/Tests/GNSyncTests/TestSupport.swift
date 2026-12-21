import Foundation
import GNCore
import GNGmail
@testable import GNStore
@testable import GNSync
import Synchronization

actor FakeTokens: AccessTokenProvider {
    func accessToken() async throws -> String { "token" }
    func invalidateAccessToken() async {}
}

/// A clock the test moves by hand. `sleep` waits for real, briefly, so loops under test do not spin.
final class ManualClock: Sendable {
    private let current: Mutex<Date>
    private let requested = Mutex<[TimeInterval]>([])

    init(_ start: Date = Date(timeIntervalSince1970: 1_700_000_000)) { current = Mutex(start) }

    /// The durations the engine asked to sleep, in order (the wait really lasts 20 ms).
    var sleeps: [TimeInterval] { requested.withLock { $0 } }

    var now: Date { current.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { current.withLock { $0 = $0.addingTimeInterval(seconds) } }

    var syncClock: SyncClock {
        SyncClock(now: { [self] in now }, sleep: { [self] seconds in
            requested.withLock { $0.append(seconds) }
            try await Task.sleep(for: .milliseconds(20))
        })
    }
}

/// Records every event an account emits.
actor EventLog {
    private var storage: [SyncEvent] = []

    init(_ stream: AsyncStream<SyncEvent>) {
        Task { [weak self] in for await event in stream { await self?.append(event) } }
    }

    private func append(_ event: SyncEvent) { storage.append(event) }

    /// What arrived so far, after letting events still in flight land (the stream is read by another task).
    var events: [SyncEvent] {
        get async {
            var last = -1
            while last != storage.count {
                last = storage.count
                try? await Task.sleep(for: .milliseconds(15))
            }
            return storage
        }
    }

    func wait(timeout: Duration = .seconds(5), until predicate: @Sendable ([SyncEvent]) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if predicate(storage) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return predicate(storage)
    }

    var statuses: [AccountSyncStatus] {
        get async { await events.compactMap { if case let .status(status) = $0.kind { status } else { nil } } }
    }

    var sends: [SendUpdate] {
        get async { await events.compactMap { if case let .send(update) = $0.kind { update } else { nil } } }
    }

    var newMessages: [NewMessage] {
        get async {
            await events.flatMap { event -> [NewMessage] in
                if case let .newMessages(list) = event.kind { return list }
                return []
            }
        }
    }

    var changedThreads: Set<String> {
        get async {
            Set(await events.flatMap { event -> [String] in
                if case let .threadsChanged(ids) = event.kind { return ids }
                return []
            })
        }
    }

    var accountIDs: Set<AccountID> {
        get async { Set(await events.map(\.accountID)) }
    }
}

/// One fictitious account against a fake Gmail, a throwaway store and a hand-moved clock.
struct Env {
    let store: MailStore
    let account: Account
    let gmail: FakeGmail
    let clock: ManualClock
    let sync: AccountSync
    let log: EventLog

    init(
        id: String = "acc-a", email: String = "alice@example.test", store existing: MailStore? = nil,
        configure: (inout SyncConfig) -> Void = { _ in }
    ) async throws {
        store = try existing ?? MailStore.inMemory()
        account = Account(id: AccountID(id), email: email, name: "Alice Test")
        try await store.save(account: account)
        gmail = FakeGmail(email: email)
        clock = ManualClock()
        var config = SyncConfig()
        configure(&config)
        let client = GmailClient(tokens: FakeTokens(), session: gmail.server.session(), governor: QuotaGovernor(unlimitedWith: .system), retry: .none)
        sync = AccountSync(accountID: account.id, client: client, store: store, config: config, clock: clock.syncClock)
        log = EventLog(sync.events)
    }

    var id: AccountID { account.id }

    func inbox(limit: Int = 500) async throws -> [MailThread] {
        try await store.threads(in: .label(id, "INBOX"), limit: limit).threads
    }

    func labels(of messageID: String) async throws -> Set<String> {
        Set(try await store.message(accountID: id, id: messageID)?.labelIDs ?? [])
    }

    /// Seeds `count` Inbox threads, newest first by index.
    @discardableResult
    func seed(_ count: Int, prefix: String = "t") -> [String] {
        (0..<count).map { index in
            let thread = "\(prefix)\(index)"
            gmail.addMessage(thread: thread, id: "m-\(thread)", ageSeconds: Int64(index * 10))
            return thread
        }
    }
}
