import Foundation
import GNCore
import GNGmail
@testable import GNSearch
import GNStore
import Testing

@Suite("GNSearch: local search through the Gmail syntax")
struct LocalSearchTests {
    @Test func aSetOfAccountsOnlyReturnsItsMembers() async throws {
        let harness = try await Harness()
        let third = Account(id: AccountID("acc-c"), email: "carol@example.test", name: "Carol Test", position: 2)
        try await harness.store.save(account: third)
        try await harness.put("in-a", account: harness.accountA.id, subject: "budget a")
        try await harness.put("in-b", account: harness.accountB.id, subject: "budget b")
        try await harness.put("in-c", account: third.id, subject: "budget c")
        let both = try await harness.search("budget", accounts: .accounts([harness.accountA.id, third.id]))
        #expect(Set(both.threadIDs) == ["in-a", "in-c"])
        // Unknown ids are ignored; an empty set finds nothing.
        let ghost = try await harness.search("budget", accounts: .accounts([harness.accountB.id, AccountID("ghost")]))
        #expect(ghost.threadIDs == ["in-b"])
        #expect(try await harness.search("budget", accounts: .accounts([])).threadIDs.isEmpty)
        #expect(Set(try await harness.search("budget", accounts: .all).threadIDs) == ["in-a", "in-b", "in-c"])
    }

    @Test func scopeInboxExcludesArchivedAndAllMailExcludesTrashAndSpam() async throws {
        let harness = try await Harness()
        try await harness.put("inbox", daysAgo: 3, subject: "invoice one")
        try await harness.put("archived", daysAgo: 2, labels: [], subject: "invoice two")
        try await harness.put("trashed", daysAgo: 1, labels: ["TRASH"], subject: "invoice three")
        try await harness.put("junk", daysAgo: 1, labels: ["SPAM"], subject: "invoice four")
        #expect(try await harness.search("invoice", mailbox: .inbox).threadIDs == ["inbox"])
        #expect(try await harness.search("invoice", mailbox: .allMail).threadIDs == ["archived", "inbox"])
        // An explicit in: wins over the scope.
        #expect(try await harness.search("invoice in:trash", mailbox: .inbox).threadIDs == ["trashed"])
        #expect(try await harness.search("invoice in:anywhere").threadIDs == ["junk", "trashed", "archived", "inbox"])
    }

    @Test func resultsAreNewestFirst() async throws {
        let harness = try await Fixtureless.three()
        #expect(try await harness.search("report").threadIDs == ["new", "mid", "old"])
    }

    @Test func structuredOperators() async throws {
        let harness = try await Harness()
        try await harness.put("unread", daysAgo: 1, labels: ["INBOX", "UNREAD"], subject: "note a")
        try await harness.put("read", daysAgo: 2, labels: ["INBOX"], subject: "note b")
        try await harness.put("star", daysAgo: 3, labels: ["INBOX", "STARRED"], subject: "note c")
        try await harness.put("att", daysAgo: 4, subject: "note d", attachments: [Attachment(partID: "1", filename: "Budget.xlsx", size: 5)])
        try await harness.put("big", daysAgo: 5, subject: "note e", size: 5_000_000)
        #expect(try await harness.search("note is:unread").threadIDs == ["unread"])
        #expect(try await harness.search("note is:read").threadIDs == ["read", "star", "att", "big"])
        #expect(try await harness.search("note is:starred").threadIDs == ["star"])
        #expect(try await harness.search("note has:attachment").threadIDs == ["att"])
        #expect(try await harness.search("note filename:budget").threadIDs == ["att"])
        #expect(try await harness.search("note larger:1M").threadIDs == ["big"])
        #expect(try await harness.search("note smaller:1M").threadIDs == ["unread", "read", "star", "att"])
        #expect(try await harness.search("note newer_than:2d").threadIDs == ["unread", "read"])
        #expect(try await harness.search("note older_than:3d").threadIDs == ["att", "big"])
    }

    @Test func booleanOperatorsAndGrouping() async throws {
        let harness = try await Harness()
        try await harness.put("ab", daysAgo: 1, subject: "alpha beta")
        try await harness.put("ac", daysAgo: 2, subject: "alpha gamma")
        try await harness.put("bc", daysAgo: 3, subject: "beta gamma")
        #expect(try await harness.search("alpha OR gamma").threadIDs == ["ab", "ac", "bc"])
        #expect(try await harness.search("alpha -beta").threadIDs == ["ac"])
        #expect(try await harness.search("(alpha OR beta) gamma").threadIDs == ["ac", "bc"])
        #expect(try await harness.search("{alpha beta} -gamma").threadIDs == ["ab"])
        #expect(try await harness.search("subject:(alpha beta)").threadIDs == ["ab"])
        #expect(try await harness.search("-alpha").threadIDs == ["bc"])
        #expect(try await harness.search("\"alpha beta\"").threadIDs == ["ab"])
    }

    @Test func fromToAndMe() async throws {
        let harness = try await Harness()
        try await harness.put("c1", daysAgo: 1, subject: "x", from: "carol@example.test")
        try await harness.put("d1", daysAgo: 2, subject: "x", from: "dave@example.test")
        try await harness.put("me1", daysAgo: 3, labels: ["SENT"], subject: "x", from: "alice@example.test")
        #expect(try await harness.search("from:carol").threadIDs == ["c1"])
        #expect(try await harness.search("from:dave@example.test").threadIDs == ["d1"])
        #expect(try await harness.search("from:me").threadIDs == ["me1"])
        let outcome = try await harness.search("to:alice")
        #expect(outcome.threadIDs.count == 3 && !outcome.isLocalExact) // To/Cc/Bcc are approximated
        #expect(try await harness.search("from:carol").isLocalExact)
    }

    @Test func labelsResolveByNameAndHyphen() async throws {
        let harness = try await Harness()
        try await harness.store.replaceLabels(
            accountID: harness.accountA.id,
            labels: [Label(id: "Label_7", accountID: harness.accountA.id, name: "My Projects")]
        )
        try await harness.put("p", daysAgo: 1, labels: ["INBOX", "Label_7"], subject: "doc")
        try await harness.put("q", daysAgo: 2, labels: ["INBOX"], subject: "doc")
        #expect(try await harness.search("doc label:my-projects").threadIDs == ["p"])
        #expect(try await harness.search("doc label:\"My Projects\"").threadIDs == ["p"])
        #expect(try await harness.search("doc -label:my-projects").threadIDs == ["q"])
    }

    @Test func absoluteDatesAndUnsupportedOperators() async throws {
        let harness = try await Harness()
        try await harness.put("recent", daysAgo: 1, subject: "memo")
        try await harness.put("ancient", daysAgo: 4_000, subject: "memo")
        #expect(try await harness.search("memo after:2020/01/01").threadIDs == ["recent"])
        #expect(try await harness.search("memo before:2020/01/01").threadIDs == ["ancient"])
        let unsupported = try await harness.search("memo list:news.example.test")
        #expect(unsupported.threadIDs == ["recent", "ancient"] && !unsupported.isLocalExact)
        #expect(try await harness.search("").results.isEmpty)
    }

    @Test func cjkQueries() async throws {
        let harness = try await Harness()
        try await harness.put("jp", daysAgo: 1, subject: "東京タワーの見学")
        try await harness.put("en", daysAgo: 2, subject: "tokyo tower")
        #expect(try await harness.search("東京").threadIDs == ["jp"])
        #expect(try await harness.search("タワー OR tower").threadIDs == ["jp", "en"])
    }

    @Test func unifiedScopeSearchesEveryAccountAndOneAccountStaysIsolated() async throws {
        let harness = try await Harness()
        try await harness.put("a1", daysAgo: 2, subject: "contract")
        try await harness.put("b1", account: harness.accountB.id, daysAgo: 1, subject: "contract")
        let unified = try await harness.search("contract", accounts: .all)
        #expect(unified.results.map(\.thread.accountID) == [harness.accountB.id, harness.accountA.id])
        #expect(try await harness.search("contract", accounts: .account(harness.accountA.id)).threadIDs == ["a1"])
        #expect(try await harness.search("contract", accounts: .account(harness.accountB.id)).threadIDs == ["b1"])
    }

    @Test func fromMeResolvesPerAccountInUnifiedSearch() async throws {
        let harness = try await Harness()
        try await harness.put("a1", daysAgo: 2, labels: ["SENT"], subject: "hi", from: "alice@example.test")
        try await harness.put("b1", account: harness.accountB.id, daysAgo: 1, labels: ["SENT"], subject: "hi", from: "bob@example.test")
        try await harness.put("b2", account: harness.accountB.id, daysAgo: 3, subject: "hi", from: "alice@example.test")
        let outcome = try await harness.search("from:me", accounts: .all)
        #expect(Set(outcome.threadIDs) == ["a1", "b1"])
    }
}

/// Small named fixtures for the ordering test.
private enum Fixtureless {
    static func three() async throws -> Harness {
        let harness = try await Harness()
        try await harness.put("old", daysAgo: 30, subject: "report")
        try await harness.put("new", daysAgo: 1, subject: "report")
        try await harness.put("mid", daysAgo: 10, subject: "report")
        return harness
    }
}
