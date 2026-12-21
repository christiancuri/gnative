import Foundation
import Synchronization

/// An in-memory Gmail: threads, history, labels, sends and drafts, behind the stub URL protocol.
final class FakeGmail: Sendable {
    struct Msg: Sendable {
        var id: String
        var threadID: String
        var labels: Set<String>
        var subject: String
        var from: String
        var to: String
        var date: Int64
        var body: String
        var rfcID: String
        var sendToken: String?
    }

    enum SendMode: Sendable { case normal, createButFail500 }

    struct HistoryEntry: Sendable {
        var id: Int
        var json: String
    }

    private final class Late: Sendable {
        let target = Mutex<FakeGmail?>(nil)
    }

    struct State: Sendable {
        var messages: [String: Msg] = [:]
        var historyID = 1_000
        var history: [HistoryEntry] = []
        var historyExpired = false
        var offline = false
        var sendMode = SendMode.normal
        var sentRaw: [String] = []
        var batchModifies: [String] = []
        var drafts: [String: String] = [:]
        var draftRaw: [String: String] = [:]
        var counter = 0
        var watches: [String] = []
        var stops = 0
        var peopleStatus = 200
        var injected: [String: [Int]] = [:]
        var threadListCalls = 0
        var threadGetCalls = 0
        var historyCalls = 0
        var filters: [String: String] = [:]
        var filterOrder: [String] = []
    }

    let state = Mutex(State())
    let email: String
    let server: StubServer

    init(email: String) {
        self.email = email
        let late = Late()
        // The handler needs `self`, which exists only after `server`: the box is filled at the end of init. The resulting reference
        // cycle lives as long as the test process; it is harmless for a throwaway fake.
        server = StubServer { request in
            guard let gmail = late.target.withLock({ $0 }) else { return StubResponse(status: 503) }
            return try gmail.handle(request)
        }
        late.target.withLock { $0 = self }
    }

    // MARK: Test-side mutations

    func with<T>(_ body: (inout State) -> T) -> T { state.withLock { body(&$0) } }

    @discardableResult
    func addMessage(
        thread: String, id: String? = nil, labels: Set<String> = ["INBOX", "UNREAD"], subject: String = "Hello", from: String = "carol@example.test",
        ageSeconds: Int64 = 0, body: String = "plain body text"
    ) -> String {
        with { state in
            state.counter += 1
            let messageID = id ?? "m-\(thread)-\(state.counter)"
            state.messages[messageID] = Msg(
                id: messageID, threadID: thread, labels: labels, subject: subject, from: from, to: email,
                date: 1_700_000_000_000 - ageSeconds * 1_000 + Int64(state.counter), body: body, rfcID: "\(messageID)@example.test", sendToken: nil
            )
            Self.log(&state, ["messagesAdded": [["message": ["id": messageID, "threadId": thread]]]])
            return messageID
        }
    }

    func changeLabels(_ id: String, add: [String] = [], remove: [String] = []) {
        with { state in
            state.messages[id]?.labels.formUnion(add)
            state.messages[id]?.labels.subtract(remove)
            var record: [String: Any] = [:]
            if !add.isEmpty { record["labelsAdded"] = [["message": ["id": id, "threadId": state.messages[id]?.threadID ?? id], "labelIds": add]] }
            if !remove.isEmpty { record["labelsRemoved"] = [["message": ["id": id, "threadId": state.messages[id]?.threadID ?? id], "labelIds": remove]] }
            Self.log(&state, record)
        }
    }

    func deleteMessage(_ id: String) {
        with { state in
            let thread = state.messages[id]?.threadID ?? id
            state.messages[id] = nil
            Self.log(&state, ["messagesDeleted": [["message": ["id": id, "threadId": thread]]]])
        }
    }

    /// Changes the mailbox without leaving a history record (what an expired history id looks like from outside).
    func silentlyChangeLabels(_ id: String, add: [String] = [], remove: [String] = []) {
        with { state in
            state.messages[id]?.labels.formUnion(add)
            state.messages[id]?.labels.subtract(remove)
            state.historyID += 1
        }
    }

    /// The next `count` calls to `"METHOD /path-suffix"` answer with `status`.
    func failNext(_ route: String, status: Int, count: Int = 1) {
        with { $0.injected[route, default: []] += Array(repeating: status, count: count) }
    }

    private static func log(_ state: inout State, _ record: [String: Any]) {
        state.historyID += 1
        var entry = record
        entry["id"] = String(state.historyID)
        state.history.append(HistoryEntry(id: state.historyID, json: Self.jsonText(entry)))
    }

    private static func text(_ data: Data) -> String { String(bytes: data, encoding: .utf8) ?? "" }

    private static func jsonText(_ object: Any) -> String {
        text((try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    private static func decodeBase64URL(_ raw: String) -> Data? {
        let standard = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: standard + String(repeating: "=", count: (4 - raw.count % 4) % 4))
    }

    private static func header(_ name: String, in text: String) -> String? {
        let line = text.split(separator: "\r\n").first { $0.lowercased().hasPrefix(name.lowercased() + ":") }
        return line.map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Server side

    private func handle(_ request: RecordedRequest) throws -> StubResponse {
        if with({ $0.offline }) { throw URLError(.notConnectedToInternet) }
        if let status = nextInjectedFailure(for: "\(request.method) \(request.path)") {
            return StubResponse(status: status, json: "{\"error\":{\"code\":\(status),\"message\":\"injected\"}}")
        }
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func param(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let path = request.path.replacingOccurrences(of: "/gmail/v1/users/me", with: "")
        switch (request.method, path) {
        case ("GET", "/profile"):
            return json(["emailAddress": email, "historyId": String(with { $0.historyID })])
        case ("GET", "/labels"):
            return json(["labels": ["INBOX", "SENT", "DRAFT", "TRASH", "SPAM", "UNREAD", "STARRED"].map { ["id": $0, "name": $0, "type": "system"] }
                + [["id": "Label_1", "name": "Projects", "type": "user"]]])
        case ("GET", "/threads"):
            return listThreads(label: query.first { $0.name == "labelIds" }?.value, max: Int(param("maxResults") ?? "") ?? 100, token: param("pageToken"))
        case ("GET", "/history"):
            return history(start: Int(param("startHistoryId") ?? "") ?? 0)
        case ("POST", "/messages/batchModify"):
            return batchModify(request.body)
        case ("POST", "/messages/send"):
            return send(request.body)
        case ("GET", "/messages"):
            return listMessages(query: param("q") ?? "")
        case ("GET", "/drafts"):
            return json(["drafts": with { $0.drafts.keys.sorted().map { ["id": $0, "message": ["id": "dm-\($0)", "threadId": "dt-\($0)"]] } }])
        case ("POST", "/drafts"):
            return saveDraft(path: path, body: request.body)
        case ("PUT", _) where path.hasPrefix("/drafts/"):
            return saveDraft(path: path, body: request.body)
        case ("DELETE", _) where path.hasPrefix("/drafts/"):
            with { $0.drafts[String(path.dropFirst("/drafts/".count))] = nil }
            return StubResponse(status: 204)
        default:
            return other(request, path: path, query: query)
        }
    }

    private func push(_ request: RecordedRequest, path: String) -> StubResponse? {
        switch (request.method, path) {
        case ("POST", "/watch"):
            with { $0.watches.append(Self.text(request.body)) }
            return json(["historyId": "1", "expiration": "4102444800000"])
        case ("POST", "/stop"):
            with { $0.stops += 1 }
            return StubResponse(status: 204)
        default:
            return nil
        }
    }

    private func nextInjectedFailure(for route: String) -> Int? {
        with { state -> Int? in
            guard let key = state.injected.keys.first(where: { route.hasSuffix($0) }), var list = state.injected[key], !list.isEmpty else { return nil }
            let status = list.removeFirst()
            state.injected[key] = list
            return status
        }
    }

    private func filterRoute(_ request: RecordedRequest, path: String) -> StubResponse? {
        switch (request.method, path) {
        case ("GET", "/settings/filters"):
            return json(["filter": with { state in state.filterOrder.compactMap { id in state.filters[id].flatMap { Self.filterObject($0, id: id) } } }])
        case ("POST", "/settings/filters"):
            return createFilter(request.body)
        case ("DELETE", _) where path.hasPrefix("/settings/filters/"):
            let id = String(path.dropFirst("/settings/filters/".count))
            return with { state in
                guard state.filters[id] != nil else { return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"nope\"}}") }
                state.filters[id] = nil
                state.filterOrder.removeAll { $0 == id }
                return StubResponse(status: 204)
            }
        default:
            return nil
        }
    }

    private func other(_ request: RecordedRequest, path: String, query: [URLQueryItem]) -> StubResponse {
        if let answer = push(request, path: path) ?? filterRoute(request, path: path) { return answer }
        if request.path.hasPrefix("/v1/people") {
            let status = with { $0.peopleStatus }
            guard status == 200 else { return StubResponse(status: status, json: "{\"error\":{\"code\":\(status),\"message\":\"scope\"}}") }
            let key = request.path.contains("otherContacts") ? "otherContacts" : "connections"
            let person: [String: Any] = [
                "resourceName": "people/\(key)", "names": [["displayName": "Dana Example"]], "emailAddresses": [["value": "dana@example.test"]],
            ]
            return json([key: [person], "nextSyncToken": "sync-1"])
        }
        if path.hasPrefix("/threads/") {
            return getThread(String(path.dropFirst("/threads/".count)))
        }
        if path.hasPrefix("/messages/") {
            return getMessage(String(path.dropFirst("/messages/".count)))
        }
        if path.hasPrefix("/drafts/") {
            let id = String(path.dropFirst("/drafts/".count))
            guard with({ $0.drafts[id] }) != nil else { return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"nope\"}}") }
            return json(["id": id, "message": ["id": "dm-\(id)", "threadId": "dt-\(id)"]])
        }
        return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"unrouted \(request.method) \(path)\"}}")
    }

    private func json(_ object: Any) -> StubResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return StubResponse(status: 200, headers: ["Content-Type": "application/json"], body: data)
    }

    private func listThreads(label: String?, max: Int, token: String?) -> StubResponse {
        with { state in
            state.threadListCalls += 1
            let inLabel = state.messages.values.filter { label == nil || $0.labels.contains(label ?? "") }
            var newest: [String: Int64] = [:]
            for message in inLabel { newest[message.threadID] = Swift.max(newest[message.threadID] ?? 0, message.date) }
            let ordered = newest.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
            let offset = token.flatMap { Int($0.dropFirst("off:".count)) } ?? 0
            let page = Array(ordered.dropFirst(offset).prefix(max))
            var body: [String: Any] = ["threads": page.map { ["id": $0, "snippet": "s", "historyId": "1"] }]
            if offset + max < ordered.count { body["nextPageToken"] = "off:\(offset + max)" }
            return json(body)
        }
    }

    private func history(start: Int) -> StubResponse {
        with { state in
            state.historyCalls += 1
            if state.historyExpired || start < 0 { return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"expired\"}}") }
            let records = state.history.filter { $0.id > start }.compactMap { entry in
                try? JSONSerialization.jsonObject(with: Data(entry.json.utf8))
            }
            return json(["history": records, "historyId": String(state.historyID)])
        }
    }

    private func batchModify(_ body: Data) -> StubResponse {
        with { state in
            guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let ids = object["ids"] as? [String] else {
                return StubResponse(status: 400, json: "{}")
            }
            state.batchModifies.append(Self.text(body))
            let add = object["addLabelIds"] as? [String] ?? []
            let remove = object["removeLabelIds"] as? [String] ?? []
            for id in ids {
                state.messages[id]?.labels.formUnion(add)
                state.messages[id]?.labels.subtract(remove)
                var record: [String: Any] = [:]
                if !add.isEmpty { record["labelsAdded"] = [["message": ["id": id, "threadId": state.messages[id]?.threadID ?? id], "labelIds": add]] }
                if !remove.isEmpty { record["labelsRemoved"] = [["message": ["id": id, "threadId": state.messages[id]?.threadID ?? id], "labelIds": remove]] }
                Self.log(&state, record)
            }
            return StubResponse(status: 204)
        }
    }

    private func send(_ body: Data) -> StubResponse {
        with { state in
            guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let raw = object["raw"] as? String,
                  let data = Self.decodeBase64URL(raw) else {
                return StubResponse(status: 400, json: "{}")
            }
            let text = Self.text(data)
            state.sentRaw.append(text)
            state.counter += 1
            let id = "sent-\(state.counter)"
            let thread = object["threadId"] as? String ?? "t-\(id)"
            let header = { (name: String) in Self.header(name, in: text) }
            state.messages[id] = Msg(
                id: id, threadID: thread, labels: ["SENT"], subject: header("Subject") ?? "", from: email, to: header("To") ?? "",
                date: 1_700_000_000_000 + Int64(state.counter), body: "sent",
                rfcID: (header("Message-ID") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "<>")),
                sendToken: header("X-Gnative-Send-Id")
            )
            Self.log(&state, ["messagesAdded": [["message": ["id": id, "threadId": thread]]]])
            if state.sendMode == .createButFail500 { return StubResponse(status: 500, json: "{\"error\":{\"code\":500,\"message\":\"boom\"}}") }
            return json(["id": id, "threadId": thread])
        }
    }

    private func listMessages(query: String) -> StubResponse {
        with { state in
            var found = Array(state.messages.values.filter { $0.labels.contains("SENT") })
            if let range = query.range(of: "rfc822msgid:") {
                let wanted = String(query[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                found = found.filter { $0.rfcID == wanted }
            }
            return json(["messages": found.sorted { $0.id < $1.id }.map { ["id": $0.id, "threadId": $0.threadID] }])
        }
    }

    private func getMessage(_ id: String) -> StubResponse {
        with { state in
            guard let message = state.messages[id] else { return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"nope\"}}") }
            return json(Self.object(message))
        }
    }

    private func getThread(_ id: String) -> StubResponse {
        with { state in
            state.threadGetCalls += 1
            let messages = state.messages.values.filter { $0.threadID == id }.sorted { $0.date < $1.date }
            guard !messages.isEmpty else { return StubResponse(status: 404, json: "{\"error\":{\"code\":404,\"message\":\"nope\"}}") }
            return json(["id": id, "historyId": String(state.historyID), "messages": messages.map(Self.object)])
        }
    }

    private static func object(_ message: Msg) -> [String: Any] {
        let data = Data(message.body.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        var headers = [
            ["name": "Subject", "value": message.subject], ["name": "From", "value": message.from], ["name": "To", "value": message.to],
            ["name": "Message-ID", "value": "<\(message.rfcID)>"],
        ]
        if let token = message.sendToken { headers.append(["name": "X-Gnative-Send-Id", "value": token]) }
        return [
            "id": message.id, "threadId": message.threadID, "labelIds": Array(message.labels).sorted(), "snippet": String(message.body.prefix(100)),
            "historyId": "1", "internalDate": String(message.date), "sizeEstimate": 500,
            "payload": ["mimeType": "text/plain", "headers": headers, "body": ["size": message.body.count, "data": data]],
        ]
    }

    private static func filterObject(_ raw: String, id: String) -> [String: Any]? {
        guard var object = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] else { return nil }
        object["id"] = id
        return object
    }

    private func createFilter(_ body: Data) -> StubResponse {
        with { state in
            state.counter += 1
            let id = "f-\(state.counter)"
            state.filters[id] = Self.text(body)
            state.filterOrder.append(id)
            return json(Self.filterObject(Self.text(body), id: id) ?? [:])
        }
    }

    private func saveDraft(path: String, body: Data) -> StubResponse {
        with { state in
            let raw = ((try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["message"] as? [String: Any])?["raw"] as? String ?? ""
            let id: String
            if path.hasPrefix("/drafts/") {
                id = String(path.dropFirst("/drafts/".count))
            } else {
                state.counter += 1
                id = "d-\(state.counter)"
            }
            state.drafts[id] = raw
            state.draftRaw[id] = raw
            return json(["id": id, "message": ["id": "dm-\(id)", "threadId": "dt-\(id)"]])
        }
    }
}
