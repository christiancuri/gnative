import Foundation
import GNAppCore
@testable import GNAuth
import GNCore
import GNGmail
import GNStore
@testable import GNSync
import Synchronization

actor FakeTokens: AccessTokenProvider {
    func accessToken() async throws -> String { "token" }
    func invalidateAccessToken() async {}
}

actor FakeNotifications: NotificationCenterClient {
    private(set) var posted: [MailNotification] = []
    private(set) var removed: [String] = []

    func post(_ notification: MailNotification) async { posted.append(notification) }
    func remove(ids: [String]) async { removed += ids }
}

actor FakeBadge: BadgeSink {
    private(set) var last: UnreadSummary?

    func update(_ summary: UnreadSummary) async { last = summary }
}

actor FakeColors: AccountColorAssigning {
    private(set) var colored: [AccountID] = []

    func assignColor(to account: AccountID) async { colored.append(account) }
    func removeColor(of account: AccountID) async { colored.removeAll { $0 == account } }
}

actor FakePasteboard: Pasteboarding {
    private(set) var copied: [String] = []

    func copy(_ text: String) async { copied.append(text) }
}

/// Records what the data source publishes.
actor UpdateLog {
    private(set) var updates: [DataSourceUpdate] = []

    init(_ stream: AsyncStream<DataSourceUpdate>) {
        Task { [weak self] in for await update in stream { await self?.append(update) } }
    }

    private func append(_ update: DataSourceUpdate) { updates.append(update) }

    func clear() async {
        try? await Task.sleep(for: .milliseconds(60))
        updates = []
    }

    func settled() async -> [DataSourceUpdate] {
        try? await Task.sleep(for: .milliseconds(120))
        return updates
    }
}

final class SignInQueue: Sendable {
    private let items: Mutex<[String]>

    init(_ emails: [String]) { items = Mutex(emails) }

    func next() -> String? { items.withLock { $0.isEmpty ? nil : $0.removeFirst() } }
    func append(_ email: String) { items.withLock { $0.append(email) } }
    func replace(_ emails: [String]) { items.withLock { $0 = emails } }
}

func eventually(timeout: Duration = .seconds(8), _ condition: @Sendable () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

/// AppServices over an in-memory store, in-memory Keychain, one fake Gmail per address and fake system pieces. Fictitious data only.
final class Harness: Sendable {
    let store: MailStore
    let tokens = InMemoryTokenStore()
    let notifications = FakeNotifications()
    let badge = FakeBadge()
    let colors = FakeColors()
    let pasteboard = FakePasteboard()
    let preferences: DomainPreferences
    let suite: String
    let gmails: [String: FakeGmail]
    let services: AppServices
    /// Stands in for Google's revoke endpoint: records each revoke call (no network), with the `users.stop` count seen at that moment.
    let revokes: RevokeRecorder
    private let queue: SignInQueue

    init(
        emails: [String] = ["alice@example.test", "bob@example.test"], store existing: MailStore? = nil,
        signIn override: (@Sendable (String?) async throws -> SignInResult)? = nil, governorClock: GmailClock? = nil,
        backgroundDownloads: Bool = false, configure: (inout AppServicesConfiguration) -> Void = { _ in }
    ) throws {
        store = try existing ?? MailStore.inMemory()
        let suite = "gnative-appcore-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        self.suite = suite
        preferences = DomainPreferences(defaults: defaults)
        let gmails = Dictionary(uniqueKeysWithValues: emails.map { ($0, FakeGmail(email: $0)) })
        self.gmails = gmails
        let queue = SignInQueue(emails)
        self.queue = queue
        let revokes = RevokeRecorder(gmails: gmails)
        self.revokes = revokes
        let oauth = OAuthClient(clientID: "test-client")
        var configuration = AppServicesConfiguration(
            store: store, tokenStore: tokens, oauthClient: oauth,
            signIn: override ?? { _ in
                let next = queue.next()
                guard let email = next else { throw AppServicesError.unknownAccount }
                return SignInResult(
                    email: email, refreshToken: "refresh-\(email)", scopes: [], accessToken: "access", accessTokenExpiry: Date().addingTimeInterval(3_600),
                    idToken: nil
                )
            },
            colors: colors,
            makeClient: { account, _ in
                // swiftlint:disable:next force_unwrapping
                GmailClient(
                    tokens: FakeTokens(), session: gmails[account.email]!.server.session(),
                    governor: governorClock.map { QuotaGovernor(config: .production, clock: $0) } ?? QuotaGovernor(unlimitedWith: .system),
                    retry: .none
                )
            }
        )
        configuration.preferences = preferences
        configuration.notificationCenter = notifications
        configuration.badge = badge
        configuration.pasteboard = pasteboard
        configuration.authSession = revokes.server.session()
        // The background prefetch is its own subject (SW-74); the other suites count requests and waits, so it is off unless asked for.
        configuration.syncConfig.prefetch.isEnabled = { backgroundDownloads }
        configure(&configuration)
        services = AppServices(configuration: configuration)
    }

    /// Queues the address the next `addAccount()` signs in with.
    func queueSignIn(_ email: String) { queue.replace([email]) }

    func gmail(_ email: String) -> FakeGmail {
        // swiftlint:disable:next force_unwrapping
        gmails[email]!
    }

    /// Adds the account and waits for its first sync to land its Inbox.
    @discardableResult
    func add(_ email: String, inbox count: Int = 0) async throws -> Account {
        let gmail = gmail(email)
        for index in 0..<count { gmail.addMessage(thread: "\(email.prefix(1))\(index)", id: "m-\(email.prefix(1))\(index)", ageSeconds: Int64(index * 10)) }
        queue.replace([email])
        let account = try await services.addAccount()
        _ = await eventually { await self.services.sync(for: account.id) != nil }
        _ = await eventually { ((try? await self.store.syncState(accountID: account.id))?.historyID) != nil }
        return account
    }
}
