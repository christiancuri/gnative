import Foundation
@testable import GNCore
import Testing

@Suite("AccountView rules")
struct AccountViewRulesTests {
    private let a = AccountID("a")
    private let b = AccountID("b")
    private let c = AccountID("c")

    @Test func jsonRoundTrips() throws {
        let views = [
            AccountView(id: AccountViewID("v1"), name: "Work", accountIDs: [a, b]),
            AccountView(id: AccountViewID("v2"), name: "Side", accountIDs: [b, c]),
        ]
        let data = AccountViewRules.encode(views)
        #expect(AccountViewRules.decode(data) == views)
        #expect(AccountViewRules.decode(nil).isEmpty)
    }

    @Test func corruptOrInvalidDataReadsAsNoViews() throws {
        #expect(AccountViewRules.decode(Data("not json".utf8)).isEmpty)
        #expect(AccountViewRules.decode(Data("{\"views\":[]}".utf8)).isEmpty)
        // One bad entry drops the whole list: nothing is kept partly.
        let good = AccountView(id: AccountViewID("v1"), name: "Work", accountIDs: [a, b])
        let lonely = AccountView(id: AccountViewID("v2"), name: "Solo", accountIDs: [a])
        #expect(AccountViewRules.decode(AccountViewRules.encode([good, lonely])).isEmpty)
        let twin = AccountView(id: AccountViewID("v1"), name: "Other", accountIDs: [b, c])
        #expect(AccountViewRules.decode(AccountViewRules.encode([good, twin])).isEmpty)
    }

    @Test func nameIsTrimmedAndBounded() throws {
        #expect(try AccountViewRules.validatedName("  Work \n") == "Work")
        #expect(throws: AccountViewError.emptyName) { try AccountViewRules.validatedName("   ") }
        #expect(throws: AccountViewError.emptyName) { try AccountViewRules.validatedName("") }
        #expect(try AccountViewRules.validatedName(String(repeating: "x", count: 40)).count == 40)
        #expect(throws: AccountViewError.nameTooLong) { try AccountViewRules.validatedName(String(repeating: "x", count: 41)) }
    }

    @Test func membersNeedTwoDistinctKnownAccountsInRailOrder() throws {
        let rail = [a, b, c]
        #expect(try AccountViewRules.normalizedMembers([c, a], railOrder: rail) == [a, c])
        #expect(throws: AccountViewError.tooFewAccounts) { try AccountViewRules.normalizedMembers([a], railOrder: rail) }
        #expect(throws: AccountViewError.tooFewAccounts) { try AccountViewRules.normalizedMembers([], railOrder: rail) }
        #expect(throws: AccountViewError.duplicateAccounts) { try AccountViewRules.normalizedMembers([a, a], railOrder: rail) }
        #expect(throws: AccountViewError.unknownAccount) { try AccountViewRules.normalizedMembers([a, AccountID("zzz")], railOrder: rail) }
    }

    @Test func pruneDropsTheRemovedAccountAndDeletesViewsLeftWithOne() {
        let work = AccountView(id: AccountViewID("work"), name: "Work", accountIDs: [a, b])
        let wide = AccountView(id: AccountViewID("wide"), name: "Wide", accountIDs: [a, b, c])
        let result = AccountViewRules.prune([work, wide], keeping: [a, c])
        #expect(result.deleted == [work.id])
        #expect(result.views.map(\.id) == [wide.id])
        #expect(result.views.first?.accountIDs == [a, c])
        #expect(result.changed)
        #expect(AccountViewRules.prune([work, wide], keeping: [a, b, c]).changed == false)
    }

    @Test func focusFilterKeepsVisibleMembersAndHidesViewsWithNone() {
        let work = AccountView(id: AccountViewID("work"), name: "Work", accountIDs: [a, b])
        let side = AccountView(id: AccountViewID("side"), name: "Side", accountIDs: [b, c])
        let shown = AccountViewRules.applyingFocus([work, side], visible: [a, b])
        #expect(shown.map(\.id) == [work.id, side.id])
        #expect(shown[1].accountIDs == [b])
        #expect(AccountViewRules.applyingFocus([work, side], visible: [c]).map(\.id) == [side.id])
        #expect(AccountViewRules.applyingFocus([work], visible: [c]).isEmpty)
    }

    @Test func badgeIsTheSumOfTheMembersUnread() {
        let rail = [RailAccount(id: a, name: "A", email: "a@example.test", unread: 3), RailAccount(id: b, name: "B", email: "b@example.test", unread: 5),
                    RailAccount(id: c, name: "C", email: "c@example.test", unread: 100)]
        #expect(AccountView(name: "Work", accountIDs: [a, b]).unread(in: rail) == 8)
    }

    @Test func scopeIncludesTheMembersOnly() {
        let work = AccountView(id: AccountViewID("work"), name: "Work", accountIDs: [a, b])
        #expect(AccountScope.view(work.id).includes(a, views: [work]))
        #expect(AccountScope.view(work.id).includes(c, views: [work]) == false)
        #expect(AccountScope.view(AccountViewID("gone")).includes(a, views: [work]) == false)
        #expect(AccountScope.all.includes(c, views: []))
    }
}

@MainActor
@Suite("MailSelectionModel with views")
struct MailSelectionModelViewTests {
    private let a = AccountID("a")
    private let b = AccountID("b")
    private let c = AccountID("c")
    private let work = AccountView(id: AccountViewID("work"), name: "Work", accountIDs: [AccountID("a"), AccountID("b")])

    private func row(_ account: AccountID, _ id: String) -> ThreadRow {
        ThreadRow(key: ThreadKey(accountID: account, threadID: id), senderName: "S", subject: "T", date: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func aViewShowsItsMembers() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        #expect(model.visibleAccountIDs == [a, b])
        #expect(model.includes(a))
        #expect(model.includes(c) == false)
    }

    @Test func anUpdateOfANonMemberAccountChangesNothing() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        model.setRows([row(a, "a1"), row(b, "b1")])
        model.selectOnly(ThreadKey(accountID: a, threadID: "a1"))
        let before = model.rows
        #expect(model.applyRows([row(c, "c9")], forAccounts: [c]) == false)
        #expect(model.rows == before)
        #expect(model.selected == [ThreadKey(accountID: a, threadID: "a1")])
        #expect(model.applyRows([row(b, "b2")], forAccounts: [b]))
        #expect(Set(model.rows.map(\.key.threadID)) == ["a1", "b2"])
    }

    @Test func deletingTheSelectedViewFallsBackToAll() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        model.setRows([row(a, "a1")])
        model.setViews([])
        #expect(model.scope == .all)
        #expect(model.rows.isEmpty)
    }

    @Test func deletingTheSelectedViewFallsBackToTheOnlyAccountLeft() {
        let model = MailSelectionModel(accountIDs: [a], views: [work], scope: .view(work.id))
        model.setViews([])
        #expect(model.scope == .account(a))
    }

    @Test func removingAMemberAccountFallsBackWhenTheViewIsPruned() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        // The window learns of the removal in this order: accounts, then views (the store pruned the view).
        model.setAccounts([a, c])
        #expect(model.scope == .view(work.id))
        model.setViews([])
        #expect(model.scope == .all)
    }

    @Test func aFocusFilteredViewWithNoVisibleMemberFallsBack() {
        let model = MailSelectionModel(accountIDs: [c], views: [], scope: .all)
        model.setViews(AccountViewRules.applyingFocus([work], visible: [c]))
        #expect(model.scope == .all)
        let other = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        other.setAccounts([c])
        #expect(other.scope == .account(c))
    }

    @Test func changingTheMembersOfTheSelectedViewClearsTheList() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        model.setRows([row(a, "a1")])
        model.selectOnly(ThreadKey(accountID: a, threadID: "a1"))
        var wider = work
        wider.accountIDs = [a, b, c]
        model.setViews([wider])
        #expect(model.scope == .view(work.id))
        #expect(model.visibleAccountIDs == [a, b, c])
        #expect(model.rows.isEmpty)
        #expect(model.selected.isEmpty)
    }

    @Test func switchingBetweenAViewAndItsMemberClearsTheSelection() {
        let model = MailSelectionModel(accountIDs: [a, b, c], views: [work], scope: .view(work.id))
        model.setRows([row(a, "a1")])
        model.selectOnly(ThreadKey(accountID: a, threadID: "a1"))
        model.scope = .account(a)
        #expect(model.selected.isEmpty)
        #expect(model.rows.isEmpty)
    }
}

@Suite("RouteStore with views")
struct RouteStoreViewTests {
    private let a = AccountID("a")
    private let viewID = AccountViewID("v1")

    @Test func aViewHasItsOwnRouteUnderViewKey() throws {
        var store = RouteStore()
        let route = AccountRoute(mailbox: .system(.starred), thread: ThreadKey(accountID: a, threadID: "t"), filter: .unread, sort: .oldest, search: "x")
        store.save(route, for: .view(viewID))
        store.save(AccountRoute(mailbox: .system(.sent)), for: .all)
        #expect(store.route(for: .view(viewID)) == route)
        #expect(store.route(for: .all).mailbox.selection == .system(.sent))
        #expect(store.route(for: .view(AccountViewID("other"))) == .inbox)
        let json = String(bytes: store.encoded() ?? Data(), encoding: .utf8) ?? ""
        #expect(json.contains("view:v1"))
    }

    @Test func relaunchRestoresASelectedView() throws {
        var store = RouteStore()
        store.save(AccountRoute(mailbox: .system(.snoozed)), for: .view(viewID))
        store.setActive(.view(viewID))
        let restored = RouteStore(data: store.encoded())
        #expect(restored.activeScope == .view(viewID))
        #expect(restored.route(for: .view(viewID)).mailbox.selection == .system(.snoozed))
    }

    @Test func pruneKeepsRoutesOfViewsThatExist() {
        var store = RouteStore()
        let gone = AccountViewID("gone")
        store.save(AccountRoute(mailbox: .system(.sent)), for: .view(viewID))
        store.save(AccountRoute(mailbox: .system(.sent)), for: .view(gone))
        store.save(AccountRoute(mailbox: .system(.sent)), for: .account(a))
        store.setActive(.view(gone))
        store.prune(keeping: [a], views: [viewID])
        #expect(store.route(for: .view(viewID)).mailbox.selection == .system(.sent))
        #expect(store.route(for: .view(gone)) == .inbox)
        #expect(store.route(for: .account(a)).mailbox.selection == .system(.sent))
        #expect(store.activeScope == nil)
    }
}
