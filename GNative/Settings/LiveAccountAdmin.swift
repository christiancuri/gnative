import Foundation
import GNAppCore
import GNCore

/// The accounts' side of Settings over the app's real services (GNAppCore's `AppServices`). The services start after the window opens, so
/// they are read from the main window model on each call; before they exist (or when they could not start) every call says so.
@MainActor
final class LiveAccountAdmin: AccountAdmin {
    private let main: MainWindowModel

    init(main: MainWindowModel) { self.main = main }

    private func services() throws -> AppServices {
        guard let services = main.services else { throw AccountAdminError.notReady }
        return services
    }

    func filters(for account: AccountID) async throws -> [FilterItem] {
        try await services().filters(for: account).map { FilterItem(id: $0.id, draft: $0.draft) }
    }

    func labels(for account: AccountID) async throws -> [LabelItem] {
        try await services().settingsLabels(for: account).map { LabelItem(id: $0.id, name: $0.name) }
    }

    func saveFilter(_ draft: FilterDraft, replacing id: String?, for account: AccountID) async throws -> FilterItem {
        let saved = try await services().saveFilter(draft, replacing: id, for: account)
        return FilterItem(id: saved.id, draft: saved.draft)
    }

    func deleteFilter(id: String, for account: AccountID) async throws {
        try await services().deleteFilter(id: id, for: account)
    }

    func cacheUsage() async -> [CacheUsageItem] {
        guard let services = try? services(), let usage = try? await services.cacheUsage() else { return [] }
        return usage.map { CacheUsageItem(accountID: $0.accountID, bytes: $0.totalBytes) }
    }

    func resetCache() async { try? await services().resetCache() }

    /// The favourites live in the preferences, which the panel resets itself.
    func resetFavorites() async {}

    func retryFailedActions() async { await (try? services())?.retryFailedActions() }

    func testPush() async { await (try? services())?.postTestNotification() }

    func removeAccount(_ id: AccountID, revokeAccess: Bool) async throws {
        try await services().removeAccount(id, revokeAccess: revokeAccess)
    }

    func reauthenticate(_ id: AccountID) async throws { try await services().reauthenticate(id) }
}

enum AccountAdminError: Error {
    /// The services have not started (or could not).
    case notReady
}
