import Foundation
@testable import GNGmail
import Testing

private let boundary = "batch_TESTBOUNDARY"

/// A multipart/mixed batch answer; `parts` are (item index, status, json body).
private func batchAnswer(_ parts: [(Int, Int, String)], extraHeaders: [String: String] = [:]) -> StubResponse {
    var text = ""
    for (index, status, json) in parts {
        let reason = status == 200 ? "OK" : "Error"
        text += "--\(boundary)\r\nContent-Type: application/http\r\nContent-ID: <response-item\(index)@gn.batch>\r\n\r\n"
        text += "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(json)\r\n"
    }
    text += "--\(boundary)--\r\n"
    return StubResponse(
        status: 200,
        headers: extraHeaders.merging(["Content-Type": "multipart/mixed; boundary=\(boundary)"]) { first, _ in first },
        body: Data(text.utf8)
    )
}

private func contentIDs(_ request: RecordedRequest) -> [String] {
    request.bodyText.components(separatedBy: "\r\n")
        .filter { $0.hasPrefix("Content-ID:") }
        .map { $0.replacingOccurrences(of: "Content-ID: <", with: "").replacingOccurrences(of: ">", with: "") }
}

@Suite("HTTP batch")
struct BatchTests {
    @Test func buildsMultipartRequestWithOneHTTPPartPerCall() async throws {
        let test = makeClient { _ in batchAnswer([(0, 200, "{\"id\":\"a\"}"), (1, 200, "{\"id\":\"b\"}")]) }
        _ = try await test.client.batch([
            .getMessage(id: "a", format: .metadata),
            .modifyMessage(id: "b", ModifyLabels(remove: ["UNREAD"])),
        ])
        let request = try #require(test.server.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/batch/gmail/v1")
        let contentType = try #require(request.headers["Content-Type"])
        #expect(contentType.hasPrefix("multipart/mixed; boundary="))
        let sent = contentType.components(separatedBy: "boundary=")[1]
        let body = request.bodyText
        let firstPart = "--\(sent)\r\nContent-Type: application/http\r\nContent-ID: <item0@gn.batch>\r\n\r\n"
            + "GET /gmail/v1/users/me/messages/a?format=metadata\r\n"
        let secondPart = "Content-ID: <item1@gn.batch>\r\n\r\nPOST /gmail/v1/users/me/messages/b/modify\r\n"
            + "Content-Type: application/json\r\n\r\n{\"addLabelIds\":[],\"removeLabelIds\":[\"UNREAD\"]}"
        #expect(body.contains(firstPart))
        #expect(body.contains(secondPart))
        #expect(body.hasSuffix("--\(sent)--\r\n"))
        #expect(await test.client.unitsCharged == GmailCost.messagesGet + GmailCost.messagesModify)
    }

    @Test func matchesOutOfOrderAnswersByContentID() async throws {
        let test = makeClient { _ in
            batchAnswer([
                (2, 200, "{\"id\":\"third\"}"),
                (0, 200, "{\"id\":\"first\"}"),
                (1, 404, errorBody(status: 404, reason: "notFound")),
            ])
        }
        let results = try await test.client.batchGetMessages(ids: ["x", "y", "z"])
        #expect(try results[0].get().id == "first")
        #expect(results[1].failure?.status == 404)
        #expect(try results[2].get().id == "third")
        #expect(test.server.requests.count == 1)
    }

    @Test func parsesPrettyPrintedBodiesWithBlankLines() async throws {
        let pretty = "{\n  \"id\": \"m1\",\n\n  \"snippet\": \"a\\nb\"\n}"
        let test = makeClient { _ in batchAnswer([(0, 200, pretty)]) }
        let results = try await test.client.batchGetMessages(ids: ["m1"])
        #expect(try results[0].get().snippet == "a\nb")
    }

    @Test func retriesOnlyThePartsThatFailedRetryably() async throws {
        let calls = CallCounter()
        let test = makeClient { request in
            if calls.next() == 0 {
                return batchAnswer([
                    (0, 200, "{\"id\":\"ok\"}"),
                    (1, 429, errorBody(status: 429, reason: "rateLimitExceeded")),
                    (2, 404, errorBody(status: 404, reason: "notFound")),
                    (3, 503, errorBody(status: 503, reason: "backendError")),
                ])
            }
            // Second POST carries only the two retryable parts, renumbered from item0.
            #expect(contentIDs(request) == ["item0@gn.batch", "item1@gn.batch"])
            return batchAnswer([(0, 200, "{\"id\":\"b\"}"), (1, 200, "{\"id\":\"d\"}")])
        }
        let results = try await test.client.batchGetMessages(ids: ["a", "b", "c", "d"])
        #expect(try results[0].get().id == "ok")
        #expect(try results[1].get().id == "b")
        #expect(results[2].failure?.status == 404)
        #expect(try results[3].get().id == "d")
        #expect(test.server.requests.count == 2)
        #expect(test.clock.sleeps == [1])
        #expect(test.server.requests[1].bodyText.contains("/messages/b?format=full"))
        #expect(test.server.requests[1].bodyText.contains("/messages/d?format=full"))
        #expect(await test.client.unitsCharged == 6 * GmailCost.messagesGet(format: .full))
    }

    @Test func partFailureSurvivesWhenRetriesRunOut() async throws {
        let test = makeClient(retry: RetryPolicy(maxRetries: 2, jitter: false)) { _ in
            batchAnswer([(0, 429, errorBody(status: 429, reason: "rateLimitExceeded"))])
        }
        let results = try await test.client.batchGetMessages(ids: ["a"])
        #expect(results[0].failure?.status == 429)
        #expect(test.server.requests.count == 3)
    }

    @Test func wholeBatchPostIsRetriedOn5xx() async throws {
        let test = makeClient(server: .sequence([
            StubResponse(status: 503, json: errorBody(status: 503, reason: "backendError")),
            batchAnswer([(0, 200, "{\"id\":\"a\"}")]),
        ]))
        let results = try await test.client.batchGetMessages(ids: ["a"])
        #expect(try results[0].get().id == "a")
        #expect(test.server.requests.count == 2)
        #expect(test.clock.sleeps == [1])
    }

    @Test func unauthorizedPartsRenewTheTokenOnceAndRepeat() async throws {
        // Shape of a Google batch part answering 401 (no Authorization on the part).
        let calls = CallCounter()
        let test = makeClient { _ in
            if calls.next() == 0 {
                return batchAnswer([(0, 401, errorBody(status: 401, reason: "required", message: "Login Required."))])
            }
            return batchAnswer([(0, 200, "{\"id\":\"a\"}")])
        }
        let results = try await test.client.batchGetMessages(ids: ["a"])
        #expect(try results[0].get().id == "a")
        #expect(await test.tokens.invalidations == 1)
        #expect(test.clock.sleeps.isEmpty)
        #expect(test.server.requests.map { $0.headers["Authorization"] } == ["Bearer token-1", "Bearer token-2"])
    }

    @Test func chunksAtFiftyCalls() async throws {
        let test = makeClient { request in
            let count = contentIDs(request).count
            return batchAnswer((0..<count).map { ($0, 200, "{\"id\":\"m\($0)\"}") })
        }
        let results = try await test.client.batchGetMessages(ids: (0..<120).map { "id\($0)" })
        #expect(results.count == 120)
        #expect(test.server.requests.map { contentIDs($0).count } == [50, 50, 20])
        #expect(await test.client.unitsCharged == 120 * GmailCost.messagesGet(format: .full))
    }

    @Test func missingPartBecomesBatchError() async throws {
        let test = makeClient { _ in batchAnswer([(0, 200, "{\"id\":\"a\"}")]) }
        let results = try await test.client.batchGetMessages(ids: ["a", "b"])
        #expect(try results[0].get().id == "a")
        guard case .batch? = results[1].failure else {
            Issue.record("expected a batch error")
            return
        }
    }

    @Test func parserHandlesBoundaryQuotingAndLFOnly() throws {
        #expect(BatchCodec.boundary(fromContentType: "multipart/mixed; boundary=\"abc\"") == "abc")
        let text = "--b\nContent-Type: application/http\nContent-ID: <response-item0@gn.batch>\n\nHTTP/1.1 200 OK\nETag: \"x\"\n\n{\"a\":1}\n--b--\n"
        let parts = try BatchCodec.parse(Data(text.utf8), boundary: "b")
        #expect(parts.count == 1)
        #expect(parts[0].contentID == "item0@gn.batch")
        #expect(parts[0].status == 200)
        #expect(parts[0].headers["etag"] == "\"x\"")
    }
}

private extension Result {
    var failure: Failure? {
        if case let .failure(error) = self { return error }
        return nil
    }
}
