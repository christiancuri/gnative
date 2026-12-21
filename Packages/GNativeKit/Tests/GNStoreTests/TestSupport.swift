import Foundation
import GNCore
@testable import GNStore

/// Two fictitious test accounts on a throwaway in-memory store.
struct Fixture {
    let store: MailStore
    let accountA = Account(id: AccountID("account-a"), email: "alice@example.test", name: "Alice Test", position: 0)
    let accountB = Account(id: AccountID("account-b"), email: "bob@example.test", name: "Bob Test", position: 1)

    init() async throws {
        store = try MailStore.inMemory()
        try await store.save(account: accountA)
        try await store.save(account: accountB)
    }

    /// Deterministic dates: `day(n)` is n days after the epoch.
    static func day(_ number: Double) -> Date {
        Date(timeIntervalSince1970: number * 86_400)
    }

    func message(
        _ id: String,
        thread: String,
        account: AccountID? = nil,
        day: Double,
        labels: [String] = [SystemLabel.inbox],
        subject: String = "Subject",
        snippet: String = "snippet",
        from: String = "carol@example.test",
        attachments: [Attachment] = []
    ) -> Message {
        Message(
            id: id,
            accountID: account ?? accountA.id,
            threadID: thread,
            internalDate: Self.day(day),
            snippet: snippet,
            subject: subject,
            from: EmailAddress(name: "Carol Test", email: from),
            to: [EmailAddress(email: "alice@example.test")],
            labelIDs: labels,
            attachments: attachments
        )
    }

    /// One thread with a single message.
    func put(_ id: String, account: AccountID? = nil, day: Double, labels: [String] = [SystemLabel.inbox], subject: String = "Subject") async throws {
        let owner = account ?? accountA.id
        try await store.upsertThread(
            accountID: owner,
            threadID: "t-\(id)",
            messages: [message(id, thread: "t-\(id)", account: owner, day: day, labels: labels, subject: subject)]
        )
    }
}

/// Records every value a stream emits, so tests can assert exactly what was (and was not) emitted.
actor Emissions<Element: Sendable> {
    private(set) var values: [Element] = []
    private var task: Task<Void, Never>?

    func start(_ stream: AsyncThrowingStream<Element, any Error>) {
        task = Task { [weak self] in
            do {
                for try await value in stream { await self?.append(value) }
            } catch {}
        }
    }

    private func append(_ value: Element) {
        values.append(value)
    }

    func stop() {
        task?.cancel()
    }

    /// Waits (up to `timeout`) until at least `count` values arrived.
    func waitFor(count: Int, timeout: Duration = .seconds(5)) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while values.count < count {
            if ContinuousClock.now > deadline { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}

func collect<Element: Sendable>(_ stream: AsyncThrowingStream<Element, any Error>) async -> Emissions<Element> {
    let emissions = Emissions<Element>()
    await emissions.start(stream)
    return emissions
}
