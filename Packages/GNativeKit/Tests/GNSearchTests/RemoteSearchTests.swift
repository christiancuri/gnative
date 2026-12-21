import Foundation
import GNCore
import GNGmail
@testable import GNSearch
import GNStore
import Testing

private func queryItems(_ request: RecordedRequest) -> [String: String] {
    let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(items.compactMap { item in item.value.map { (item.name, $0) } }, uniquingKeysWith: { first, _ in first })
}

@Suite("GNSearch: local + server merge")
struct RemoteSearchTests {
    @Test func serverOnlyThreadsAreHydratedStoredAndMergedNewestFirst() async throws {
        let remote = threadJSON(id: "t-remote", subject: "zeppelin proposal", from: "sender@example.test", daysAgo: 0.5, body: "zeppelin details")
        let harness = try await Harness(handlerA: gmailHandler(listIDs: ["t-remote", "t-local", "t-cached"], threads: ["t-remote": remote]))
        try await harness.put("t-local", daysAgo: 5, subject: "zeppelin local")
        try await harness.put("t-cached", daysAgo: 2, subject: "unrelated words") // cached, but the local index cannot find it

        let outcome = try await harness.search("zeppelin")
        #expect(outcome.threadIDs == ["t-remote", "t-cached", "t-local"])
        #expect(outcome.results.map(\.source) == [.remote, .remote, .local])
        #expect(outcome.remoteFailures.isEmpty)

        // Only the thread the cache lacked was fetched; and it is in the store now.
        let paths = harness.serverA.requests.map(\.path)
        #expect(paths.filter { $0.hasSuffix("/threads/t-remote") }.count == 1)
        #expect(!paths.contains { $0.hasSuffix("/threads/t-local") || $0.hasSuffix("/threads/t-cached") })
        let stored = try #require(await harness.store.thread(accountID: harness.accountA.id, id: "t-remote"))
        #expect(stored.subject == "zeppelin proposal" && stored.hasAttachments)
        #expect(stored.participants.first?.email == "sender@example.test")
        // Hydrated by headers only (40 quota units, not 120): the bodies are fetched and indexed when the thread is opened.
        let fetch = try #require(harness.serverA.requests.first { $0.path.hasSuffix("/threads/t-remote") })
        #expect(queryItems(fetch)["format"] == "metadata")
        let hits = try await harness.store.search(SearchQuery(terms: [SearchTerm("details")]))
        #expect(hits.isEmpty)
    }

    @Test func sameThreadFromBothSourcesAppearsOnce() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: ["t1", "t1", "t2"]))
        try await harness.put("t1", daysAgo: 1, subject: "dup word")
        try await harness.put("t2", daysAgo: 2, subject: "dup word")
        let outcome = try await harness.search("dup")
        #expect(outcome.threadIDs == ["t1", "t2"])
        #expect(outcome.results.allSatisfy { $0.source == .local })
        #expect(!harness.serverA.requests.contains { $0.path.contains("/threads/") })
    }

    @Test func remoteQueryCarriesTheScope() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: []))
        _ = try await harness.search("from:ana {a b}", mailbox: .inbox)
        _ = try await harness.search("in:sent invoice", mailbox: .inbox)
        _ = try await harness.search("invoice", mailbox: .allMail)
        let queries = harness.serverA.requests.compactMap { queryItems($0)["q"] }
        #expect(queries == ["from:ana (a OR b) in:inbox", "in:sent invoice", "invoice"])
        #expect(queryItems(try #require(harness.serverA.requests.first))["maxResults"] == "25")
    }

    @Test func serverFailureKeepsTheLocalAnswer() async throws {
        let harness = try await Harness(handlerA: { _ in StubResponse(status: 403, json: "{\"error\":{\"code\":403,\"message\":\"denied\"}}") })
        try await harness.put("t1", daysAgo: 1, subject: "survivor")
        let outcome = try await harness.search("survivor")
        #expect(outcome.threadIDs == ["t1"])
        #expect(outcome.remoteFailures.keys.contains(harness.accountA.id))
    }

    @Test func unifiedSearchAsksEachAccountAndSkipsAccountsWithoutClient() async throws {
        let remoteB = threadJSON(id: "b-remote", subject: "shared topic", from: "x@example.test", daysAgo: 0.2)
        let harness = try await Harness(
            handlerA: gmailHandler(listIDs: ["a-remote"]),
            handlerB: gmailHandler(listIDs: ["b-remote"], threads: ["b-remote": remoteB])
        )
        _ = harness.serverA
        // a-remote cannot be fetched (404): it is dropped, the rest stands.
        try await harness.put("a1", daysAgo: 3, subject: "shared topic")
        let outcome = try await harness.search("shared", accounts: .all)
        #expect(outcome.threadIDs == ["b-remote", "a1"])
        #expect(outcome.results.map(\.thread.accountID) == [harness.accountB.id, harness.accountA.id])
        #expect(harness.serverA.requests.contains { $0.path.hasSuffix("/threads") })
        #expect(harness.serverB.requests.contains { $0.path.hasSuffix("/threads") })
    }

    @Test func accountScopeNeverAsksTheOtherAccount() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: []), handlerB: gmailHandler(listIDs: []))
        _ = try await harness.search("anything", accounts: .account(harness.accountA.id))
        #expect(!harness.serverA.requests.isEmpty)
        #expect(harness.serverB.requests.isEmpty)
    }

    @Test func emptyQueryAsksNobody() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: ["x"]))
        let outcome = try await harness.search("   ")
        #expect(outcome.results.isEmpty && harness.serverA.requests.isEmpty)
    }

    @Test func localAnswerIsDeliveredBeforeTheServerAnswers() async throws {
        let harness = try await Harness(handlerA: gmailHandler(listIDs: [], delay: 0.1))
        try await harness.put("t1", daysAgo: 1, subject: "early bird")
        let partial = Box<[String]>()
        let outcome = try await harness.service.search("early", scope: SearchScope(accounts: .account(harness.accountA.id))) { local in
            await partial.set(local.threadIDs)
        }
        #expect(await partial.value == ["t1"])
        #expect(outcome.threadIDs == ["t1"])
    }
}

actor Box<Value: Sendable> {
    private(set) var value: Value?
    func set(_ newValue: Value) { value = newValue }
}

@Suite("GNSearch: Narrow it down and highlighting")
struct NarrowTests {
    @Test func suggestsTheTopSenderAttachmentAndLabelUpToThree() async throws {
        let harness = try await Harness()
        try await harness.store.replaceLabels(
            accountID: harness.accountA.id,
            labels: [
                Label(id: "L1", accountID: harness.accountA.id, name: "Work Stuff"),
                Label(id: "INBOX", accountID: harness.accountA.id, name: "INBOX", kind: .system),
            ]
        )
        let pdf = [Attachment(partID: "1", filename: "a.pdf", size: 1)]
        try await harness.put("1", daysAgo: 1, labels: ["INBOX", "L1", "UNREAD"], subject: "budget", from: "boss@example.test", attachments: pdf)
        try await harness.put("2", daysAgo: 2, labels: ["INBOX"], subject: "budget", from: "boss@example.test")
        try await harness.put("3", daysAgo: 3, labels: ["INBOX"], subject: "budget", from: "other@example.test")
        let outcome = try await harness.search("budget")
        #expect(outcome.suggestions.map(\.operatorText) == ["from:boss@example.test", "has:attachment", "label:work-stuff"])
        #expect(outcome.suggestions.map(\.kind) == [.sender, .attachment, .label])
        #expect(outcome.suggestions[0].matchCount == 2 && outcome.suggestions[0].title == "Boss Test")
        #expect(outcome.suggestions[0].applied(to: "budget") == "budget from:boss@example.test")
    }

    @Test func doesNotSuggestOperatorsAlreadyInTheQuery() async throws {
        let harness = try await Harness()
        let pdf = [Attachment(partID: "1", filename: "a.pdf", size: 1)]
        try await harness.put("1", daysAgo: 1, subject: "budget", from: "boss@example.test", attachments: pdf)
        try await harness.put("2", daysAgo: 2, labels: ["INBOX", "UNREAD"], subject: "budget", from: "boss@example.test")
        let outcome = try await harness.search("budget from:boss has:attachment")
        #expect(outcome.suggestions.map(\.kind) == [])
        let single = try await harness.search("budget from:boss")
        #expect(single.suggestions.map(\.kind) == [.attachment, .unread])
    }

    @Test func noSuggestionsForASingleResult() async throws {
        let harness = try await Harness()
        try await harness.put("1", daysAgo: 1, subject: "lonely")
        #expect(try await harness.search("lonely").suggestions.isEmpty)
    }

    @Test func highlightTermsAreThePositiveText() {
        let terms = QueryParser.parse("budget \"final draft\" -spam subject:Review from:ana has:attachment +exact Budget").expression.highlightTerms
        #expect(terms == ["budget", "final draft", "Review", "exact"])
        #expect(QueryParser.parse("-(a b)").expression.highlightTerms.isEmpty)
    }

    @Test func highlighterIgnoresCaseAndAccentsAndMergesOverlaps() {
        let text = "Reunião de Orçamento: reuniao final"
        let ranges = SearchHighlighter.ranges(of: ["reuniao", "ORCAMENTO", "uni"], in: text)
        #expect(ranges.map { String(text[$0]) } == ["Reunião", "Orçamento", "reuniao"])
        #expect(SearchHighlighter.ranges(of: ["zzz", ""], in: text).isEmpty)
    }
}

@Suite("GNSearch: Gmail thread mapping")
struct MapperTests {
    @Test func parsesAddressLists() {
        let list = GmailThreadMapper.parseAddresses("\"Doe, Jane\" <jane@example.test>, bob@example.test, Ana <ana@example.test>, junk")
        #expect(list == [
            EmailAddress(name: "Doe, Jane", email: "jane@example.test"),
            EmailAddress(email: "bob@example.test"),
            EmailAddress(name: "Ana", email: "ana@example.test"),
        ])
        #expect(GmailThreadMapper.parseAddresses("").isEmpty)
    }

    @Test func parsesRFC2822Dates() throws {
        let date = try #require(GmailThreadMapper.parseDate("Tue, 14 Nov 2023 22:13:20 +0000 (UTC)"))
        #expect(date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(GmailThreadMapper.parseDate("not a date") == nil)
    }

    @Test func mapsHeadersLabelsAndAttachments() throws {
        let json = threadJSON(id: "t1", subject: "Hi", from: "who@example.test", labels: ["INBOX", "UNREAD"])
        let thread = try JSONDecoder().decode(GmailThread.self, from: Data(json.utf8))
        let messages = GmailThreadMapper.messages(from: thread, accountID: AccountID("a"))
        let message = try #require(messages.first)
        #expect(message.subject == "Hi" && message.isUnread && message.threadID == "t1")
        #expect(message.from == EmailAddress(name: "Remote Sender", email: "who@example.test"))
        #expect(message.attachments == [Attachment(partID: "1", attachmentID: "att-1", filename: "report.pdf", mimeType: "application/pdf", size: 10)])
        #expect(GmailThreadMapper.plainText(in: thread.messages?.first?.payload) == "plain body text")
    }
}
