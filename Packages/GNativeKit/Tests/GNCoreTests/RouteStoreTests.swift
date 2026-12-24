import Foundation
import GNCore
import Testing

struct RouteStoreTests {
    private let a = AccountID("a")
    private let b = AccountID("b")

    private func route(_ mailbox: MailboxSelection, thread: String? = nil, account: AccountID, filter: ListFilter = .all) -> AccountRoute {
        AccountRoute(mailbox: mailbox, thread: thread.map { ThreadKey(accountID: account, threadID: $0) }, filter: filter)
    }

    @Test func firstVisitIsInbox() {
        let store = RouteStore()
        #expect(store.route(for: .account(a)) == .inbox)
        #expect(store.route(for: .all) == .inbox)
    }

    @Test func switchingAToBBackToARestoresA() {
        var store = RouteStore()
        store.save(route(.system(.starred), thread: "t1", account: a, filter: .unread), for: .account(a))
        store.save(route(.system(.sent), account: b), for: .account(b))
        #expect(store.route(for: .account(a)).mailbox.selection == .system(.starred))
        #expect(store.route(for: .account(a)).thread?.threadID == "t1")
        #expect(store.route(for: .account(a)).filter == .unread)
        #expect(store.route(for: .account(b)).mailbox.selection == .system(.sent))
    }

    @Test func savingForBLeavesAUntouched() {
        var store = RouteStore()
        let before = route(.system(.starred), thread: "t1", account: a)
        store.save(before, for: .account(a))
        store.save(route(.system(.inbox), thread: "n1", account: b), for: .account(b))
        #expect(store.route(for: .account(a)) == before)
    }

    @Test func aDeletedLabelFallsBackToInbox() {
        let store = RouteStore()
        let withLabel = route(.label(a, "L1"), thread: "t1", account: a)
        #expect(store.validated(withLabel) { _, _ in false }.mailbox.selection == .system(.inbox))
        #expect(store.validated(withLabel) { _, _ in false }.thread == nil)
        #expect(store.validated(withLabel) { _, _ in true } == withLabel)
        let system = route(.system(.sent), thread: "t2", account: a)
        #expect(store.validated(system) { _, _ in false } == system)
    }

    @Test func removedAccountsAreDropped() {
        var store = RouteStore()
        store.save(route(.system(.sent), account: a), for: .account(a))
        store.save(route(.system(.sent), account: b), for: .account(b))
        store.save(route(.system(.starred), account: a), for: .all)
        store.setActive(.account(b))
        store.prune(keeping: [a], views: [])
        #expect(store.route(for: .account(b)) == .inbox)
        #expect(store.route(for: .account(a)).mailbox.selection == .system(.sent))
        #expect(store.route(for: .all).mailbox.selection == .system(.starred))
        #expect(store.activeScope == nil)
    }

    @Test func persistenceRoundTrips() throws {
        var store = RouteStore()
        let thread = ThreadKey(accountID: a, threadID: "t")
        store.save(AccountRoute(mailbox: .label(a, "L1"), thread: thread, filter: .starred, sort: .oldest, search: "invoice"), for: .account(a))
        store.setActive(.account(a))
        let restored = RouteStore(data: try #require(store.encoded()))
        #expect(restored == store)
        #expect(restored.activeScope == .account(a))
        #expect(restored.route(for: .account(a)).search == "invoice")
        #expect(RouteStore(data: Data("not json".utf8)) == RouteStore())
        #expect(RouteStore(data: nil) == RouteStore())
    }
}
