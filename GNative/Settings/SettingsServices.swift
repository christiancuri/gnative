import Foundation
import GNCore

/// A label an account can apply from a filter.
struct LabelItem: Hashable, Identifiable {
    var id: String
    var name: String
}

/// A Gmail filter of an account: its id and what the editor shows.
struct FilterItem: Hashable, Identifiable {
    var id: String
    var draft: FilterDraft
}

/// What one account takes on this Mac.
struct CacheUsageItem: Hashable {
    var accountID: AccountID
    var bytes: Int64
}

/// The local library: signatures and templates (GNStore).
@MainActor
protocol SettingsLibrary: AnyObject {
    func signatures() async -> [Signature]
    func save(_ signature: Signature) async
    func deleteSignature(id: String) async
    func templates() async -> [Template]
    func save(_ template: Template) async
    func deleteTemplate(id: String) async
}

/// What Settings asks of the accounts: Gmail filters and labels, the cache, maintenance, sign-in.
/// The live implementation is `LiveAccountAdmin` over GNAppCore's `AppServices`; the fixture (`FixtureAccountAdmin`) answers the captures
/// and `GN_FIXTURES=1`.
@MainActor
protocol AccountAdmin: AnyObject {
    func filters(for account: AccountID) async throws -> [FilterItem]
    func labels(for account: AccountID) async throws -> [LabelItem]
    func saveFilter(_ draft: FilterDraft, replacing id: String?, for account: AccountID) async throws -> FilterItem
    func deleteFilter(id: String, for account: AccountID) async throws
    func cacheUsage() async -> [CacheUsageItem]
    func resetCache() async
    func resetFavorites() async
    func retryFailedActions() async
    func testPush() async
    func removeAccount(_ id: AccountID, revokeAccess: Bool) async throws
    func reauthenticate(_ id: AccountID) async throws
}

enum CLITool: Hashable, CaseIterable {
    case claude, codex

    var title: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }
}

/// What the search found about a command-line tool.
struct CLIInfo: Hashable {
    enum State: Hashable { case ready, notSignedIn, notFound, problem }
    var tool: CLITool
    var state: State
    var path: String?
    /// A sentence that says what is wrong (for tooltips and the accessibility label).
    var detail: String
}

struct ModelOption: Hashable {
    /// Empty is the provider's default.
    var id: String
    var title: String
}

enum ConnectionResult: Hashable {
    case idle
    case testing
    case ok(model: String, seconds: Double)
    case failed(String)
}

/// AI configuration backed by the Keychain and the CLIs.
@MainActor
protocol AISettings: AnyObject {
    func cliInfo() async -> [CLIInfo]
    func locate(_ tool: CLITool, path: URL?) async
    func hasKey(_ provider: GNCore.AIProvider) -> Bool
    func saveKey(_ key: String, for provider: GNCore.AIProvider) throws
    func removeKey(for provider: GNCore.AIProvider) throws
    func models(for preferences: AIPreferences) async -> [ModelOption]
    func testConnection(_ preferences: AIPreferences) async -> ConnectionResult
}

/// Everything Settings talks to besides the preferences and the colours.
@MainActor
struct SettingsServices {
    var library: any SettingsLibrary
    var accounts: any AccountAdmin
    var ai: any AISettings
}
