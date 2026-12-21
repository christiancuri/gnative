import Foundation
import GNCore
import GNGmail
import GNSearch
import GNStore
import Synchronization

actor FakeTokens: AccessTokenProvider {
    func accessToken() async throws -> String { "token" }
    func invalidateAccessToken() async {}
}

/// Two fictitious accounts, a throwaway store and one stub server per account.
struct Harness {
    let store: MailStore
    let accountA = Account(id: AccountID("acc-a"), email: "alice@example.test", name: "Alice Test", position: 0)
    let accountB = Account(id: AccountID("acc-b"), email: "bob@example.test", name: "Bob Test", position: 1)
    let serverA: StubServer
    let serverB: StubServer
    let service: SearchService
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// `handlerA`/`handlerB`: the fake Gmail of each account. `nil` means no client (local only).
    init(handlerA: StubServer.Handler? = nil, handlerB: StubServer.Handler? = nil) async throws {
        store = try MailStore.inMemory()
        try await store.save(account: accountA)
        try await store.save(account: accountB)
        serverA = StubServer(handler: handlerA ?? { _ in StubResponse(status: 404) })
        serverB = StubServer(handler: handlerB ?? { _ in StubResponse(status: 404) })
        var clients: [AccountID: GmailClient] = [:]
        if handlerA != nil { clients[accountA.id] = Self.client(serverA) }
        if handlerB != nil { clients[accountB.id] = Self.client(serverB) }
        let reference = now
        service = SearchService(store: store, clients: clients, now: { reference })
    }

    static func client(_ server: StubServer) -> GmailClient {
        GmailClient(tokens: FakeTokens(), session: server.session(), governor: QuotaGovernor(unlimitedWith: .system), retry: .none)
    }

    /// `daysAgo` counts back from `now`.
    func date(daysAgo: Double) -> Date {
        now.addingTimeInterval(-daysAgo * 86_400)
    }

    @discardableResult
    func put(
        _ id: String,
        account: AccountID? = nil,
        daysAgo: Double = 1,
        labels: [String] = ["INBOX"],
        subject: String = "Hello",
        from: String = "carol@example.test",
        size: Int = 1_000,
        attachments: [Attachment] = []
    ) async throws -> String {
        let owner = account ?? accountA.id
        let message = Message(
            id: "m-\(id)", accountID: owner, threadID: id, internalDate: date(daysAgo: daysAgo), sizeEstimate: size, snippet: "snippet",
            subject: subject, from: EmailAddress(name: from.split(separator: "@").first.map { $0.capitalized + " Test" }, email: from),
            to: [EmailAddress(email: "alice@example.test")],
            labelIDs: labels, attachments: attachments
        )
        try await store.upsertThread(accountID: owner, threadID: id, messages: [message])
        return id
    }

    func search(_ text: String, mailbox: SearchMailbox = .allMail, accounts: AccountSelection? = nil) async throws -> SearchOutcome {
        try await service.search(text, scope: SearchScope(mailbox: mailbox, accounts: accounts ?? .account(accountA.id)))
    }
}

extension SearchOutcome {
    var threadIDs: [String] { results.map(\.thread.id) }
}

/// A `threads.get` body for the fake server.
func threadJSON(id: String, subject: String, from: String, daysAgo: Double = 0.5, labels: [String] = ["INBOX"], body: String = "plain body text") -> String {
    let millis = Int64((Date(timeIntervalSince1970: 1_700_000_000).timeIntervalSince1970 - daysAgo * 86_400) * 1000)
    let data = Data(body.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    let labelList = labels.map { "\"\($0)\"" }.joined(separator: ",")
    return """
    {"id":"\(id)","historyId":"9","messages":[{"id":"m-\(id)","threadId":"\(id)","labelIds":[\(labelList)],"snippet":"s","historyId":"9",
     "internalDate":"\(millis)","sizeEstimate":500,"payload":{"mimeType":"multipart/mixed","headers":[
     {"name":"Subject","value":"\(subject)"},{"name":"From","value":"Remote Sender <\(from)>"},{"name":"To","value":"alice@example.test"}],
     "parts":[{"partId":"0","mimeType":"text/plain","body":{"size":10,"data":"\(data)"}},
     {"partId":"1","mimeType":"application/pdf","filename":"report.pdf","body":{"attachmentId":"att-1","size":10}}]}}]}
    """
}

/// Routes the Gmail calls the search makes: `threads.list` answers `listIDs`, `threads.get` answers `threads[id]`.
func gmailHandler(listIDs: [String], threads: [String: String] = [:], delay: TimeInterval = 0) -> StubServer.Handler {
    { request in
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        if request.path.hasSuffix("/threads") {
            let items = listIDs.map { "{\"id\":\"\($0)\"}" }.joined(separator: ",")
            return StubResponse(json: "{\"threads\":[\(items)]}")
        }
        if let id = request.path.split(separator: "/").last.map(String.init), let json = threads[id] { return StubResponse(json: json) }
        return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"nope\"}}")
    }
}
