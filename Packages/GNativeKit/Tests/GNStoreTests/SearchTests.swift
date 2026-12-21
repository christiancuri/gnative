import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: local search (FTS5 + trigram)")
struct SearchTests {
    private func index(
        _ fixture: Fixture,
        _ id: String,
        day: Double,
        subject: String,
        body: String? = nil,
        account: AccountID? = nil,
        labels: [String] = ["INBOX"]
    ) async throws {
        try await fixture.put(id, account: account, day: day, labels: labels, subject: subject)
        if let body { try await fixture.store.indexBodyText(accountID: account ?? fixture.accountA.id, messageID: id, text: body) }
    }

    private func ids(_ fixture: Fixture, _ text: String, account: [AccountID]? = nil) async throws -> [String] {
        let hits = try await fixture.store.search(SearchQuery(terms: [SearchTerm(text)], accountIDs: account))
        return hits.map(\.threadID)
    }

    @Test func matchesWholeWordsIgnoringCaseAndAccents() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "m1", day: 1, subject: "Café da manhã")
        try await index(fixture, "m2", day: 2, subject: "Ação urgente")
        #expect(try await ids(fixture, "cafe") == ["t-m1"])
        #expect(try await ids(fixture, "ACAO") == ["t-m2"])
        #expect(try await ids(fixture, "caf").isEmpty)
        let prefix = try await fixture.store.search(SearchQuery(terms: [SearchTerm("caf", isPrefix: true)]))
        #expect(prefix.map(\.threadID) == ["t-m1"])
    }

    @Test func bodyTextIsSearchableAndSurvivesMetadataUpdates() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "m1", day: 1, subject: "Plain", body: "the quarterly zeppelin report")
        #expect(try await ids(fixture, "zeppelin") == ["t-m1"])
        try await fixture.put("m1", day: 1, labels: ["INBOX", "STARRED"], subject: "Plain")
        #expect(try await ids(fixture, "zeppelin") == ["t-m1"])
    }

    @Test func allTermsMustMatchAndNegationsExclude() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "m1", day: 1, subject: "alpha beta")
        try await index(fixture, "m2", day: 2, subject: "alpha gamma")
        let both = try await fixture.store.search(SearchQuery(terms: [SearchTerm("alpha"), SearchTerm("beta")]))
        #expect(both.map(\.threadID) == ["t-m1"])
        let without = try await fixture.store.search(SearchQuery(terms: [SearchTerm("alpha"), SearchTerm("beta", isNegated: true)]))
        #expect(without.map(\.threadID) == ["t-m2"])
        let onlyNegative = try await fixture.store.search(SearchQuery(terms: [SearchTerm("beta", isNegated: true)]))
        #expect(onlyNegative.isEmpty)
    }

    @Test func userTextIsNeverFTSSyntax() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "m1", day: 1, subject: "plain words")
        for hostile in ["\"", "AND OR NOT", "subject:plain", "plain*", "(", "-", "NEAR(a b)"] {
            _ = try await ids(fixture, hostile)
        }
        #expect(try await ids(fixture, "plain") == ["t-m1"])
    }

    @Test func fieldScopeAndLabelAndAccountFilters() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "m1", day: 1, subject: "invoice", labels: ["INBOX"])
        try await index(fixture, "m2", day: 2, subject: "invoice", account: fixture.accountB.id, labels: ["SENT"])
        try await fixture.store.indexBodyText(accountID: fixture.accountA.id, messageID: "m1", text: "invoice in body only")
        #expect(try await ids(fixture, "invoice").count == 2)
        #expect(try await ids(fixture, "invoice", account: [fixture.accountB.id]) == ["t-m2"])
        let bySender = try await fixture.store.search(SearchQuery(terms: [SearchTerm("carol", field: .sender)]))
        #expect(bySender.count == 2)
        let wrongField = try await fixture.store.search(SearchQuery(terms: [SearchTerm("carol", field: .subject)]))
        #expect(wrongField.isEmpty)
        let sent = try await fixture.store.search(SearchQuery(terms: [SearchTerm("invoice")], labelID: "SENT"))
        #expect(sent.map(\.threadID) == ["t-m2"])
    }

    @Test func threadsAreGroupedAndOrderedNewestFirst() async throws {
        let fixture = try await Fixture()
        try await fixture.store.upsertThread(
            accountID: fixture.accountA.id, threadID: "t1",
            messages: [
                fixture.message("a", thread: "t1", day: 1, subject: "meeting notes"),
                fixture.message("b", thread: "t1", day: 2, subject: "meeting notes"),
            ]
        )
        try await index(fixture, "m3", day: 5, subject: "meeting notes")
        let hits = try await fixture.store.search(SearchQuery(terms: [SearchTerm("meeting")]))
        #expect(hits.count == 2)
        #expect(hits.map(\.threadID) == ["t-m3", "t1"])
    }

    // MARK: CJK

    @Test func cjkMessagesGoToTheTrigramIndexOnly() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "latin", day: 1, subject: "hello world")
        try await index(fixture, "jp", day: 2, subject: "東京タワーの見学", body: "来週の予定について")
        #expect(try await fixture.store.trigramIndexedCount() == 1)
        #expect(try await ids(fixture, "タワー") == ["t-jp"])
        #expect(try await ids(fixture, "予定について") == ["t-jp"])
        #expect(try await ids(fixture, "大阪城").isEmpty)
    }

    @Test func shortCJKTermsFallBackToLike() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "jp", day: 1, subject: "東京へ行く")
        try await index(fixture, "kr", day: 2, subject: "서울 방문 계획")
        #expect(try await ids(fixture, "東京") == ["t-jp"])
        #expect(try await ids(fixture, "서울") == ["t-kr"])
        let mixed = try await fixture.store.search(SearchQuery(terms: [SearchTerm("東京"), SearchTerm("行く")]))
        #expect(mixed.map(\.threadID) == ["t-jp"])
        let excluded = try await fixture.store.search(SearchQuery(terms: [SearchTerm("方文", isNegated: true), SearchTerm("東京")]))
        #expect(excluded.map(\.threadID) == ["t-jp"])
    }

    @Test func deletingMessagesAndAccountsCleansBothIndexes() async throws {
        let fixture = try await Fixture()
        try await index(fixture, "jp", day: 1, subject: "東京タワー")
        try await index(fixture, "b1", day: 2, subject: "東京タワー", account: fixture.accountB.id)
        #expect(try await fixture.store.trigramIndexedCount() == 2)
        try await fixture.store.deleteThread(accountID: fixture.accountA.id, threadID: "t-jp")
        #expect(try await fixture.store.trigramIndexedCount() == 1)
        try await fixture.store.removeAccount(id: fixture.accountB.id)
        #expect(try await fixture.store.trigramIndexedCount() == 0)
        let leftovers = try await fixture.store.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM messages_fts") }
        #expect(leftovers == 0)
    }
}
