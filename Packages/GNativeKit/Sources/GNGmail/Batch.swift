import Foundation

/// One call inside a batch. Only idempotent calls are offered, since a batch retries its failed parts.
public struct BatchCall: Sendable {
    let call: Call

    public static func getMessage(id: String, format: MessageFormat = .full) -> BatchCall {
        BatchCall(call: GmailClient.getMessageCall(id: id, format: format))
    }

    public static func getThread(id: String, format: MessageFormat = .full) -> BatchCall {
        BatchCall(call: GmailClient.getThreadCall(id: id, format: format))
    }

    public static func modifyMessage(id: String, _ change: ModifyLabels) -> BatchCall {
        BatchCall(call: GmailClient.modifyMessageCall(id: id, change: change))
    }

    public static func trashMessage(id: String) -> BatchCall {
        BatchCall(call: GmailClient.trashMessageCall(id: id))
    }

    public static func untrashMessage(id: String) -> BatchCall {
        BatchCall(call: GmailClient.untrashMessageCall(id: id))
    }

    public static func getAttachment(messageId: String, attachmentId: String) -> BatchCall {
        BatchCall(call: GmailClient.attachmentCall(messageId: messageId, attachmentId: attachmentId))
    }
}

/// The successful answer of one batch part.
public struct BatchResponse: Sendable, Equatable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw GmailError.decoding(operation: "batch", message: String(describing: error))
        }
    }
}

struct ParsedPart: Sendable {
    var contentID: String
    var status: Int
    var headers: [String: String]
    var body: Data
}

enum BatchCodec {
    static let maxCalls = 50
    private static let idSuffix = "@gn.batch"

    static func contentID(_ index: Int) -> String { "item\(index)\(idSuffix)" }

    static func makeBody(_ calls: [Call], boundary: String) -> Data {
        var text = ""
        for (index, call) in calls.enumerated() {
            text += "--\(boundary)\r\nContent-Type: application/http\r\nContent-ID: <\(contentID(index))>\r\n\r\n"
            text += "\(call.method) \(call.pathAndQuery)\r\n"
            if let body = call.body {
                text += "Content-Type: \(call.contentType)\r\n\r\n"
                text += String(bytes: body, encoding: .utf8) ?? ""
            }
            text += "\r\n"
        }
        text += "--\(boundary)--\r\n"
        return Data(text.utf8)
    }

    static func boundary(fromContentType header: String?) -> String? {
        guard let header else { return nil }
        for piece in header.split(separator: ";").dropFirst() {
            let pair = piece.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0].lowercased() == "boundary" {
                return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return nil
    }

    /// Splits a `multipart/mixed` answer into HTTP responses. The order is not guaranteed: callers match by Content-ID.
    static func parse(_ data: Data, boundary: String) throws -> [ParsedPart] {
        let text = (String(bytes: data, encoding: .utf8) ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        let delimiter = "--" + boundary
        var parts: [ParsedPart] = []
        for chunk in text.components(separatedBy: delimiter).dropFirst() {
            if chunk.hasPrefix("--") { break }
            let trimmed = chunk.drop { $0 == "\n" }
            guard let split = trimmed.range(of: "\n\n") else { continue }
            let partHeaders = headers(String(trimmed[..<split.lowerBound]))
            let http = trimmed[split.upperBound...]
            guard let id = partHeaders["content-id"] else { continue }
            let (head, body) = http.range(of: "\n\n").map { (http[..<$0.lowerBound], http[$0.upperBound...]) } ?? (http, "")
            var lines = head.split(separator: "\n", omittingEmptySubsequences: true)
            guard !lines.isEmpty else { throw GmailError.batch("empty part") }
            let statusLine = lines.removeFirst().split(separator: " ")
            guard statusLine.count >= 2, let status = Int(statusLine[1]) else {
                throw GmailError.batch("bad status line in batch response")
            }
            parts.append(ParsedPart(
                contentID: normalize(id), status: status,
                headers: headers(lines.joined(separator: "\n")), body: Data(body.utf8)
            ))
        }
        return parts
    }

    /// `<response-item3@gn.batch>` answers `<item3@gn.batch>`.
    private static func normalize(_ id: String) -> String {
        var value = id.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t"))
        if value.hasPrefix("response-") { value.removeFirst("response-".count) }
        return value
    }

    private static func headers(_ block: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in block.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            result[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return result
    }
}

extension GmailClient {
    /// Runs the calls as HTTP batches of up to 50 and returns one result per call, in order.
    /// Parts that fail for a retryable reason (429, 5xx) are retried with backoff; a 401 renews the token once.
    public func batch(_ calls: [BatchCall]) async throws -> [Result<BatchResponse, GmailError>] {
        var results: [Result<BatchResponse, GmailError>] = []
        var start = 0
        while start < calls.count {
            let end = min(start + BatchCodec.maxCalls, calls.count)
            results += try await runBatch(calls[start..<end].map(\.call))
            start = end
        }
        return results
    }

    public func batchGetMessages(ids: [String], format: MessageFormat = .full) async throws -> [Result<GmailMessage, GmailError>] {
        try await batch(ids.map { .getMessage(id: $0, format: format) }).map { result in
            result.flatMap { response in
                Result { try response.decode(GmailMessage.self) }.mapError { $0 as? GmailError ?? .batch("\($0)") }
            }
        }
    }

    private func runBatch(_ calls: [Call]) async throws -> [Result<BatchResponse, GmailError>] {
        var outcomes = [Result<BatchResponse, GmailError>?](repeating: nil, count: calls.count)
        var pending = Array(calls.indices)
        var attemptNumber = 0
        var renewed = false
        while !pending.isEmpty {
            let parts: [String: ParsedPart]
            do {
                parts = try await postBatch(pending.map { calls[$0] })
            } catch let error as GmailError {
                guard error.failure != .permanent, let delay = retry.delay(attempt: attemptNumber, error: error) else { throw error }
                try await clock.sleep(delay)
                attemptNumber += 1
                continue
            }
            var retryable: [Int] = []
            var hasUnauthorized = false
            var worst: GmailError?
            for (position, index) in pending.enumerated() {
                let outcome = outcome(parts[BatchCodec.contentID(position)], call: calls[index])
                // The latest outcome is kept even for parts that will be retried: it is the answer if retries run out.
                outcomes[index] = outcome
                if case let .failure(error) = outcome, error.status == 401, !renewed {
                    hasUnauthorized = true
                    retryable.append(index)
                } else if case let .failure(error) = outcome, calls[index].retry.allows(error) {
                    retryable.append(index)
                    worst = worst ?? error
                }
            }
            if hasUnauthorized {
                renewed = true
                await tokens.invalidateAccessToken()
                pending = retryable
                continue
            }
            guard let worst, !retryable.isEmpty, let delay = retry.delay(attempt: attemptNumber, error: worst) else { break }
            try await clock.sleep(delay)
            attemptNumber += 1
            pending = retryable
        }
        return outcomes.enumerated().map { $0.element ?? self.outcome(nil, call: calls[$0.offset]) }
    }

    /// Turns a parsed part into a result; a missing part is a batch error.
    private func outcome(_ part: ParsedPart?, call: Call) -> Result<BatchResponse, GmailError> {
        guard let part else { return .failure(.batch("missing response for \(call.operation)")) }
        if (200..<300).contains(part.status) {
            return .success(BatchResponse(status: part.status, headers: part.headers, body: part.body))
        }
        return .failure(GmailError.parse(operation: call.operation, status: part.status, data: part.body, retryAfter: part.headers["retry-after"]))
    }

    /// One `POST /batch/gmail/v1`; returns the parts keyed by the Content-ID of the request part.
    private func postBatch(_ calls: [Call]) async throws -> [String: ParsedPart] {
        let boundary = "gnbatch_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var call = Call(
            operation: "batch", method: "POST", path: "/batch/gmail/v1",
            body: BatchCodec.makeBody(calls, boundary: boundary),
            contentType: "multipart/mixed; boundary=\(boundary)",
            cost: calls.reduce(0) { $0 + $1.cost }, retry: .idempotent
        )
        call.service = .gmail
        try await governor.acquire(call.cost)
        var request = try await makeRequest(call)
        request.setValue("multipart/mixed", forHTTPHeaderField: "Accept")
        var (data, response) = try await transport(request, operation: "batch")
        if response.statusCode == 401 {
            await tokens.invalidateAccessToken()
            try await governor.acquire(call.cost)
            request = try await makeRequest(call)
            (data, response) = try await transport(request, operation: "batch")
        }
        guard (200..<300).contains(response.statusCode) else {
            let error = GmailError.parse(
                operation: "batch", status: response.statusCode, data: data,
                retryAfter: response.value(forHTTPHeaderField: "Retry-After")
            )
            if error.failure == .rateLimited { await governor.noteRateLimited(operation: "batch", retryAfter: error.retryAfter) }
            throw error
        }
        guard let responseBoundary = BatchCodec.boundary(fromContentType: response.value(forHTTPHeaderField: "Content-Type")) else {
            throw GmailError.batch("batch response without boundary")
        }
        let parts = try BatchCodec.parse(data, boundary: responseBoundary)
        return Dictionary(parts.map { ($0.contentID, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
