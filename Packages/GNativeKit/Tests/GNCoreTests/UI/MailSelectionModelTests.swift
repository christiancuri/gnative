import Foundation
@testable import GNCore
import Testing

@MainActor
@Suite("MailSelectionModel")
struct MailSelectionModelTests {
    private let personal = AccountID("personal")
    private let nodo = AccountID("nodo")
    private let atelier = AccountID("atelier")

    private func row(_ account: AccountID, _ id: String, minutesAgo: Int, unread: Bool = false) -> ThreadRow {
        ThreadRow(
            key: ThreadKey(accountID: account, threadID: id),
            senderName: "Sender \(id)",
            subject: "Subject \(id)",
            date: Date(timeIntervalSince1970: 1_800_000_000 - Double(minutesAgo * 60)),
            isUnread: unread
        )
    }

    private func makeModel(scope: AccountScope = .all) -> MailSelectionModel {
        let model = MailSelectionModel(accountIDs: [personal, nodo, atelier], scope: scope)
        model.setRows([row(personal, "p1", minutesAgo: 1), row(nodo, "n1", minutesAgo: 2), row(atelier, "a1", minutesAgo: 3), row(nodo, "n2", minutesAgo: 4)])
        return model
    }

    @Test func updateFromAnotherAccountChangesNothing() {
        let model = makeModel(scope: .account(nodo))
        model.setRows([row(nodo, "n1", minutesAgo: 2), row(nodo, "n2", minutesAgo: 4)])
        model.selectOnly(ThreadKey(accountID: nodo, threadID: "n2"))
        let rowsBefore = model.rows
        let selectedBefore = model.selected
        let focusedBefore = model.focused

        let applied = model.applyRows([row(personal, "p9", minutesAgo: 0)], forAccounts: [personal, atelier])

        #expect(applied == false)
        #expect(model.rows == rowsBefore)
        #expect(model.selected == selectedBefore)
        #expect(model.focused == focusedBefore)
    }

    @Test func updateOfVisibleAccountReplacesOnlyItsRows() {
        let model = makeModel()
        model.selectOnly(ThreadKey(accountID: atelier, threadID: "a1"))
        let applied = model.applyRows([row(nodo, "n3", minutesAgo: 0)], forAccounts: [nodo])
        #expect(applied)
        #expect(model.rows.map(\.key.threadID) == ["n3", "p1", "a1"])
        // The selection in another account survives.
        #expect(model.selected == [ThreadKey(accountID: atelier, threadID: "a1")])
    }

    @Test func updateDropsSelectionOfRemovedThreads() {
        let model = makeModel()
        model.selectOnly(ThreadKey(accountID: nodo, threadID: "n2"))
        model.applyRows([row(nodo, "n1", minutesAgo: 2)], forAccounts: [nodo])
        #expect(model.selected.isEmpty)
        #expect(model.focused == nil)
    }

    @Test func updateScopedToAnotherAccountDoesNotTouchHiddenAccountRows() {
        let model = makeModel(scope: .account(nodo))
        model.setRows([row(nodo, "n1", minutesAgo: 2)])
        // A mixed update: the visible account has changes, the other does not matter.
        model.applyRows([row(nodo, "n5", minutesAgo: 0), row(personal, "p5", minutesAgo: 0)], forAccounts: [nodo, personal])
        #expect(model.rows.map(\.key.threadID) == ["n5"])
    }

    @Test func commandAndShiftClick() {
        let model = makeModel()
        let keys = model.rows.map(\.key)
        model.selectOnly(keys[0])
        model.toggle(keys[2])
        #expect(model.selected == [keys[0], keys[2]])
        #expect(model.isMultiSelection)
        model.selectOnly(keys[1])
        model.extend(to: keys[3])
        #expect(model.selected == Set(keys[1...3]))
        model.toggle(keys[2])
        #expect(model.selected == [keys[1], keys[3]])
    }

    @Test func scopeAndMailboxChangesClearTheSelection() {
        let model = makeModel()
        model.selectOnly(model.rows[0].key)
        model.scope = .account(nodo)
        #expect(model.selected.isEmpty)
        #expect(model.rows.isEmpty)
        model.setRows([row(nodo, "n1", minutesAgo: 1)])
        model.selectOnly(model.rows[0].key)
        model.mailbox = .system(.starred)
        #expect(model.selected.isEmpty)
    }

    @Test func moveFocusClampsAtTheEnds() {
        let model = makeModel()
        model.moveFocus(by: 1)
        #expect(model.focused == model.rows.first?.key)
        model.moveFocus(by: 10)
        #expect(model.focused == model.rows.last?.key)
        model.moveFocus(by: -10)
        #expect(model.focused == model.rows.first?.key)
    }

    @Test func pinnedRowsSortFirst() {
        let model = makeModel()
        var pinned = row(atelier, "a2", minutesAgo: 500)
        pinned.isPinned = true
        model.applyRows([pinned], forAccounts: [atelier])
        #expect(model.rows.first?.key.threadID == "a2")
    }
}
