import Foundation
import GNCore
import Observation

/// "Filter Messages Like These…": the filter the Filters page opens with. The Settings window may already be open on that page, so
/// it also watches `revision`.
@MainActor
@Observable
final class FilterPrefill {
    static let shared = FilterPrefill()

    private(set) var revision = 0
    @ObservationIgnored private var pending: (account: AccountID, draft: FilterDraft)?

    func set(_ draft: FilterDraft, for account: AccountID) {
        pending = (account, draft)
        revision += 1
    }

    /// The draft waiting for this account, once.
    func take(for account: AccountID) -> FilterDraft? {
        guard let pending, pending.account == account else { return nil }
        self.pending = nil
        return pending.draft
    }
}
