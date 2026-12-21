import Foundation
import GNCore

/// Keeps the visible list in step with the data source. The rules that fixed the original bug live here, away from SwiftUI so
/// they can be tested: an update names the accounts that changed, and only the ones in view touch the list and the selection.
@MainActor
public final class WindowListCoordinator {
    public let selection: MailSelectionModel
    private let dataSource: any MainWindowDataSource
    private let query: @MainActor () -> ThreadQuery

    public init(selection: MailSelectionModel, dataSource: any MainWindowDataSource, query: @escaping @MainActor () -> ThreadQuery) {
        self.selection = selection
        self.dataSource = dataSource
        self.query = query
    }

    /// Loads the list of the current query.
    public func reload() async {
        selection.setRows(await dataSource.threads(for: query()))
    }

    /// An update of other accounts leaves the list and the selection alone. Returns whether the list was reloaded.
    @discardableResult
    public func apply(_ update: DataSourceUpdate) async -> Bool {
        let visible = update.changedAccounts.intersection(selection.visibleAccountIDs)
        guard !visible.isEmpty else { return false }
        let rows = await dataSource.threads(for: query())
        selection.applyRows(rows, forAccounts: visible)
        return true
    }

    /// A click on a notification: the account, the mailbox and the thread it names, never the unified list.
    public func apply(_ intent: NavigationIntent) async {
        let dataSource = dataSource
        await selection.apply(intent) { await dataSource.threads(for: $0) }
    }
}
