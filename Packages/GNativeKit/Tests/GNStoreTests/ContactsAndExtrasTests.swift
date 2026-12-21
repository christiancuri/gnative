import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: contacts")
struct ContactsTests {
    @Test func sentFrequencyAndRecencyRankFirstThenSource() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        let id = fixture.accountA.id
        try await store.replaceContacts(
            accountID: id, source: .contacts,
            contacts: [
                Contact(resourceName: "people/1", displayName: "Maria Souza", emails: ["maria@example.test"]),
                Contact(resourceName: "people/2", displayName: "Marco Polo", emails: ["marco@example.test"]),
            ],
            syncToken: "s1"
        )
        try await store.replaceContacts(
            accountID: id, source: .directory,
            contacts: [Contact(resourceName: "dir/1", source: .directory, displayName: "Marta Dir", emails: ["marta@example.test"])],
            syncToken: nil
        )
        let marco = EmailAddress(name: "Marco Polo", email: "Marco@Example.test")
        for _ in 0..<3 { try await store.recordSentRecipients(accountID: id, recipients: [marco], at: Fixture.day(10)) }
        try await store.recordSentRecipients(accountID: id, recipients: [EmailAddress(email: "maria@example.test")], at: Fixture.day(20))
        let ranked = try await store.suggestions(accountID: id, prefix: "mar")
        #expect(ranked.map(\.email) == ["marco@example.test", "maria@example.test", "marta@example.test"])
        #expect(zip(ranked, ranked.dropFirst()).allSatisfy { $0.score > $1.score })
        #expect(try await store.contactSyncToken(accountID: id, source: .contacts) == "s1")
        #expect(try await store.suggestions(accountID: id, prefix: "marco poL").map(\.email) == ["marco@example.test"])
        #expect(try await store.suggestions(accountID: id, prefix: "ma", limit: 2).count == 2)
        #expect(try await store.suggestions(accountID: id, prefix: "zzz").isEmpty)
        // A prefix of the domain suggests too.
        #expect(try await store.suggestions(accountID: id, prefix: "example.te", limit: 2).count == 2)
        #expect(try await store.suggestions(accountID: id, prefix: "marco@exa").map(\.email) == ["marco@example.test"])
    }

    @Test func blocklistAndAccountScope() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await store.replaceContacts(
            accountID: fixture.accountA.id, source: .otherContacts,
            contacts: [Contact(resourceName: "oc/1", source: .otherContacts, displayName: "Spam Bot", emails: ["bot@example.test"])], syncToken: nil
        )
        #expect(try await store.suggestions(accountID: fixture.accountA.id, prefix: "bot").count == 1)
        #expect(try await store.suggestions(accountID: fixture.accountB.id, prefix: "bot").isEmpty)
        try await store.block(email: "BOT@example.test", accountID: fixture.accountA.id)
        #expect(try await store.suggestions(accountID: fixture.accountA.id, prefix: "bot").isEmpty)
        try await store.unblock(email: "bot@example.test", accountID: fixture.accountA.id)
        #expect(try await store.suggestions(accountID: fixture.accountA.id, prefix: "bot").count == 1)
    }

    @Test func fullListSyncReplacesTheSource() async throws {
        let fixture = try await Fixture()
        let id = fixture.accountA.id
        let old = Contact(resourceName: "p/1", displayName: "Old One", emails: ["old@example.test"])
        let fresh = Contact(resourceName: "p/2", displayName: "New One", emails: ["new@example.test"])
        try await fixture.store.replaceContacts(accountID: id, source: .contacts, contacts: [old], syncToken: "a")
        try await fixture.store.replaceContacts(accountID: id, source: .contacts, contacts: [fresh], syncToken: "b")
        #expect(try await fixture.store.suggestions(accountID: id, prefix: "one").map(\.email) == ["new@example.test"])
    }
}

@Suite("GNStore: signatures, templates, snoozes, pins, account removal")
struct ExtrasTests {
    @Test func signaturesAndAssignments() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await store.save(signature: Signature(id: "s1", name: "Work", bodyHTML: "<b>A</b>", position: 1))
        try await store.save(signature: Signature(id: "s2", name: "Home", position: 0))
        #expect(try await store.signatures().map(\.id) == ["s2", "s1"])
        let assignment = SignatureAssignment(
            accountID: fixture.accountA.id, address: "alice@example.test", newMessageSignatureID: "s1", replySignatureID: "s2"
        )
        try await store.assign(assignment)
        #expect(try await store.signatureAssignment(accountID: fixture.accountA.id, address: "ALICE@example.test")?.newMessageSignatureID == "s1")
        try await store.deleteSignature(id: "s1")
        let after = try await store.signatureAssignment(accountID: fixture.accountA.id, address: "alice@example.test")
        #expect(after?.newMessageSignatureID == nil && after?.replySignatureID == "s2")
    }

    @Test func templatesRoundTrip() async throws {
        let fixture = try await Fixture()
        let template = Template(
            id: "t1", name: "Intro", subject: "Hello", bodyHTML: "<p>hi</p>", to: [EmailAddress(email: "x@example.test")],
            cc: [EmailAddress(name: "Y", email: "y@example.test")], position: 2
        )
        try await fixture.store.save(template: template)
        #expect(try await fixture.store.templates() == [template])
        try await fixture.store.deleteTemplate(id: "t1")
        #expect(try await fixture.store.templates().isEmpty)
    }

    @Test func snoozesWakeInOrder() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        let late = Snooze(accountID: fixture.accountA.id, threadID: "t1", until: Fixture.day(9), createdAt: Fixture.day(1), operationID: 4, remoteLabelID: "L9")
        try await store.save(snooze: late)
        try await store.save(snooze: Snooze(accountID: fixture.accountB.id, threadID: "t2", until: Fixture.day(5), createdAt: Fixture.day(1)))
        #expect(try await store.dueSnoozes(now: Fixture.day(6)).map(\.threadID) == ["t2"])
        #expect(try await store.dueSnoozes(now: Fixture.day(10)).map(\.threadID) == ["t2", "t1"])
        #expect(try await store.snooze(accountID: fixture.accountA.id, threadID: "t1") == late)
        try await store.removeSnooze(accountID: fixture.accountA.id, threadID: "t1")
        #expect(try await store.snoozes(accountID: fixture.accountA.id).isEmpty)
    }

    @Test func pinsArePerAccountAndNewestFirst() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await store.pin(accountID: fixture.accountA.id, threadID: "t1", at: Fixture.day(1))
        try await store.pin(accountID: fixture.accountA.id, threadID: "t2", at: Fixture.day(2))
        try await store.pin(accountID: fixture.accountB.id, threadID: "t1", at: Fixture.day(3))
        #expect(try await store.pins(accountID: fixture.accountA.id).map(\.threadID) == ["t2", "t1"])
        try await store.unpin(accountID: fixture.accountA.id, threadID: "t1")
        #expect(try await store.isPinned(accountID: fixture.accountA.id, threadID: "t1") == false)
        #expect(try await store.isPinned(accountID: fixture.accountB.id, threadID: "t1"))
    }

    @Test func removingAnAccountDeletesItsDataAndOnlyItsData() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        for owner in [fixture.accountA.id, fixture.accountB.id] {
            try await fixture.put("m-\(owner.rawValue)", account: owner, day: 1, labels: ["INBOX", "UNREAD"])
            try await store.replaceLabels(accountID: owner, labels: [Label(id: "INBOX", accountID: owner, name: "INBOX", kind: .system)])
            try await store.setSyncState(SyncState(accountID: owner, historyID: 5))
            try await store.save(draft: Draft(accountID: owner))
            try await store.pin(accountID: owner, threadID: "t", at: Fixture.day(1))
            try await store.save(snooze: Snooze(accountID: owner, threadID: "t", until: Fixture.day(2)))
            try await store.recordSentRecipients(accountID: owner, recipients: [EmailAddress(email: "z@example.test")])
            try await store.enqueue(send: OutboxSend(accountID: owner, draftID: "d", messageIDHeader: "<d>", token: "t", mime: Data(), sendAt: Fixture.day(1)))
            _ = try await store.record(accountID: owner, kind: .archive, changes: [OperationChange(messageID: "m-\(owner.rawValue)", remove: ["INBOX"])])
        }
        try await store.removeAccount(id: fixture.accountA.id)
        let tables = [
            "threads", "messages", "message_labels", "thread_labels", "labels", "sync_state",
            "drafts", "pins", "snoozes", "sent_recipients", "sends", "operations",
        ]
        let counts = try await store.writer.read { db in
            try tables.map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0) WHERE account_id = ?", arguments: [fixture.accountA.id.rawValue]) ?? -1 }
        }
        #expect(counts == Array(repeating: 0, count: tables.count))
        #expect(try await store.accounts().map(\.id) == [fixture.accountB.id])
        #expect(try await store.thread(accountID: fixture.accountB.id, id: "t-m-account-b") != nil)
        #expect(try await store.unreadCounts(accountID: fixture.accountB.id)["INBOX"] == nil)
        #expect(try await store.syncState(accountID: fixture.accountB.id)?.historyID == 5)
    }
}
