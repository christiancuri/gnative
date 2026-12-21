import AppKit
import Foundation
import GNAuth
import GNCore
import GNDesign
import GNGmail
import GNPush
import GNStore
import GNSync

/// Gives a new account its colour and takes it back when the account goes (the `AccountColorStore` of GNDesign in the app).
public protocol AccountColorAssigning: Sendable {
    func assignColor(to account: AccountID) async
    func removeColor(of account: AccountID) async
}

public struct DesignColorAssigner: AccountColorAssigning {
    private let store: AccountColorStore

    public init(store: AccountColorStore) {
        self.store = store
    }

    public func assignColor(to account: AccountID) async {
        await MainActor.run { _ = store.ensureTint(for: account.rawValue) }
    }

    public func removeColor(of account: AccountID) async {
        await MainActor.run { store.removeTint(for: account.rawValue) }
    }
}

public struct SystemPasteboard: Pasteboarding {
    public init() {}

    public func copy(_ text: String) async {
        await MainActor.run {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

/// Everything `AppServices` touches outside itself, so tests replace each piece.
public struct AppServicesConfiguration: Sendable {
    public var store: MailStore
    public var tokenStore: any TokenStore
    public var oauthClient: OAuthClient
    /// Runs the Google sign-in (browser included). `loginHint` pre-fills the address when reconnecting.
    public var signIn: @Sendable (_ loginHint: String?) async throws -> SignInResult
    /// Builds the Gmail client of an account.
    public var makeClient: @Sendable (_ account: Account, _ tokens: any AccessTokenProvider) -> GmailClient
    /// The session the authenticators use to refresh tokens.
    public var authSession: URLSession
    public var colors: any AccountColorAssigning
    public var preferences: DomainPreferences
    public var notificationCenter: any NotificationCenterClient
    public var pasteboard: any Pasteboarding
    public var badge: any BadgeSink
    public var syncConfig: SyncConfig
    public var clock: SyncClock
    public var pushTransport: any PushTransport
    public var pushConfig: PushConfig
    public var deviceID: String
    /// Revoke the refresh token at Google when an account is removed (off in tests: no network).
    public var revokeOnRemove: Bool
    /// Follow network and wake notifications (reconnect push, sync now). On in the app, off in tests.
    public var monitorsSystem = false
    /// "Syncing…" in the footer is dropped when the account has shown no sign of life (a status or a count) for this long, whatever the
    /// engine says: a stuck cycle can never keep the footer on for good.
    public var syncStaleAfter: TimeInterval = 180

    public init(
        store: MailStore,
        tokenStore: any TokenStore,
        oauthClient: OAuthClient,
        signIn: @escaping @Sendable (String?) async throws -> SignInResult,
        colors: any AccountColorAssigning,
        makeClient: @escaping @Sendable (Account, any AccessTokenProvider) -> GmailClient = { _, tokens in GmailClient(tokens: tokens) }
    ) {
        self.store = store
        self.tokenStore = tokenStore
        self.oauthClient = oauthClient
        self.signIn = signIn
        self.colors = colors
        self.makeClient = makeClient
        authSession = .shared
        preferences = DomainPreferences()
        notificationCenter = NoNotifications()
        pasteboard = SystemPasteboard()
        badge = NoBadge()
        syncConfig = SyncConfig()
        clock = .system
        pushTransport = URLSessionPushTransport()
        pushConfig = PushConfig()
        deviceID = DeviceIdentity.stableID()
        revokeOnRemove = true
    }

    /// The `users.watch` topic the app bundle declares (`GNPushTopic` in Info.plist); `nil` when absent or empty, which keeps push off.
    public static func pushTopic(in bundle: Bundle = .main) -> String? {
        pushTopic(from: bundle.object(forInfoDictionaryKey: "GNPushTopic"))
    }

    static func pushTopic(from value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// The production setup: the default database, the login Keychain, the real notification centre and the Dock badge.
    @MainActor
    public static func live(colors: AccountColorStore, watchTopic: String? = nil) throws -> AppServicesConfiguration {
        let client = try OAuthClient.load()
        let google = GoogleSignIn(client: client)
        var configuration = AppServicesConfiguration(
            store: try MailStore.open(),
            tokenStore: KeychainTokenStore(),
            oauthClient: client,
            signIn: { hint in
                try await google.signIn(loginHint: hint) { url in
                    SignInLinks.shared.record(url)
                    await MainActor.run { _ = NSWorkspace.shared.open(url) }
                }
            },
            colors: DesignColorAssigner(store: colors)
        )
        configuration.notificationCenter = SystemNotificationCenter()
        configuration.badge = DockBadgeSink()
        configuration.syncConfig.watchTopic = watchTopic ?? pushTopic()
        configuration.monitorsSystem = true
        // 25 metadata threads are 1,000 quota units: inside the burst, so the first rows appear at once.
        configuration.syncConfig.firstPageSize = 25
        let domain = configuration.preferences
        configuration.syncConfig.prefetch.isEnabled = { domain.downloadInBackground }
        configuration.syncConfig.prefetch.environmentAllows = { PowerConditions.allowsBackgroundWork() }
        // Bodies and attachments the prefetch stores stop at 2 GiB of cache; the user's own opens are never refused.
        configuration.syncConfig.prefetch.cacheLimitBytes = 2 * 1_024 * 1_024 * 1_024
        return configuration
    }
}
