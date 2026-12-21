import Foundation
@testable import GNAI
import Testing

private let anthropicSSE = """
event: message_start
data: {"type":"message_start","message":{"model":"claude-sonnet-5-5"}}

event: ping
data: {"type":"ping"}

event: content_block_delta
data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel"}}

event: content_block_delta
data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lo"}}

event: message_stop
data: {"type":"message_stop"}


"""

private let openAISSE = """
data: {"model":"gpt-5-2026","choices":[{"delta":{"role":"assistant","content":""}}]}

data: {"model":"gpt-5-2026","choices":[{"delta":{"content":"Hi"}}]}

data: {"model":"gpt-5-2026","choices":[{"delta":{"content":" there"},"finish_reason":"stop"}]}

data: [DONE]


"""

private func chunks(_ stream: AIStream) async throws -> [AIChunk] {
    var out: [AIChunk] = []
    for try await chunk in stream { out.append(chunk) }
    return out
}

@Suite("GNAI Anthropic provider")
struct AnthropicProviderTests {
    private func provider(_ host: String, key: String = "k", route: @escaping AIStubProtocol.Route) -> AnthropicProvider {
        AnthropicProvider(apiKey: APIKey(key), session: AIStubProtocol.session(host: host, route: route))
            .withBaseURL("https://\(host)")
    }

    @Test func streamsTextAndSendsKeyAndModel() async throws {
        let host = "anthropic-stream.test"
        let provider = provider(host, key: "sk-ant-test") { _ in sseResponse(anthropicSSE) }
        let got = try await chunks(provider.stream(simpleRequest(.draft)))
        #expect(got == [.model("claude-sonnet-5-5"), .text("Hel"), .text("lo"), .done])
        let sent = try #require(AIStubProtocol.requests(host).first)
        #expect(sent.url.path == "/v1/messages")
        #expect(sent.header("x-api-key") == "sk-ant-test")
        #expect(sent.header("anthropic-version") == "2023-06-01")
        let body = try #require(sent.json)
        #expect(body["model"] as? String == "claude-sonnet-5-5")
        #expect(body["stream"] as? Bool == true)
        #expect(body["system"] as? String == "sys")
        #expect(body["max_tokens"] as? Int == 100)
        #expect(AIStubProtocol.requests(host).count == 1)
    }

    @Test func shortTasksUseTheSmallModelAndTestReturnsTheModel() async throws {
        let host = "anthropic-short.test"
        let provider = provider(host) { _ in sseResponse(anthropicSSE.replacingOccurrences(of: "claude-sonnet-5-5", with: "claude-haiku-5-5")) }
        let text = try await collectText(provider.stream(AITasks.summarizeRequest("mail")))
        #expect(text == "Hello")
        #expect(try await provider.test() == "claude-haiku-5-5")
        let sent = AIStubProtocol.requests(host)
        #expect(sent.count == 2)
        #expect(sent.allSatisfy { $0.json?["model"] as? String == "claude-haiku-5-5" })
    }

    @Test func errorStatuses() async throws {
        let host = "anthropic-errors.test"
        let route: AIStubProtocol.Route = { request in
            switch request.header("x-api-key") {
            case "bad": .reply(status: 401, body: "{\"error\":\"secret body\"}")
            case "slow": .reply(status: 429, headers: ["Retry-After": "7"])
            default: .reply(status: 500)
            }
        }
        func failure(_ key: String) async -> AIError? {
            do {
                _ = try await collectText(provider(host, key: key, route: route).stream(simpleRequest(.draft)))
                return nil
            } catch {
                return error
            }
        }
        #expect(await failure("bad") == .unauthorized)
        #expect(await failure("slow") == .rateLimited(retryAfter: .seconds(7)))
        #expect(await failure("boom") == .http(500))
    }

    @Test func inStreamErrorEventMapsToRateLimit() async throws {
        let provider = provider("anthropic-inerror.test") { _ in
            sseResponse("event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"rate_limit_error\",\"message\":\"x\"}}\n\n")
        }
        await #expect(throws: AIError.rateLimited(retryAfter: nil)) { try await collectText(provider.stream(simpleRequest(.draft))) }
    }

    @Test func networkErrorWhenNothingListens() async throws {
        let provider = provider("anthropic-down.test") { _ in .failure(.cannotConnectToHost) }
        await #expect(throws: AIError.network) { try await collectText(provider.stream(simpleRequest(.draft))) }
    }

    @Test func truncatedStreamIsAnErrorNotASilentSuccess() async throws {
        let body = "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"par\"}}\n\n"
        let provider = provider("anthropic-truncated.test") { _ in sseResponse(body) }
        let error = await #expect(throws: AIError.self) { try await collectText(provider.stream(simpleRequest(.draft))) }
        guard case .badResponse = error else {
            Issue.record("expected badResponse, got \(String(describing: error))")
            return
        }
    }

    @Test func idleTimeoutWhenTheServerNeverAnswers() async throws {
        let provider = provider("anthropic-idle.test") { _ in .silent }.withIdleTimeout(.milliseconds(200))
        await #expect(throws: AIError.timeout) { try await collectText(provider.stream(simpleRequest(.draft))) }
    }

    @Test func droppingTheStreamClosesTheConnection() async throws {
        let host = "anthropic-drop.test"
        let event = "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"a\"}}\n\n"
        let provider = provider(host) { _ in .chunksThenHang(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [event]) }
        // The stream lives only inside the consumer task: when it leaves the loop, nothing holds the stream any more.
        let first = Task { () -> AIChunk? in
            for try await chunk in provider.stream(simpleRequest(.draft)) { return chunk }
            return nil
        }
        #expect(try await first.value == .text("a"))
        // The consumer left the loop: the stream is dropped and the URLSession call must be cancelled.
        #expect(await eventually { AIStubProtocol.stoppedCount(host) >= 1 }, "connection not closed")
    }
}

@Suite("GNAI OpenAI provider")
struct OpenAIProviderTests {
    @Test func streamsWithBearerAndCompletionTokenLimit() async throws {
        let host = "openai-stream.test"
        let session = AIStubProtocol.session(host: host) { _ in sseResponse(openAISSE) }
        let provider = OpenAIProvider.openAI(apiKey: APIKey("sk-test"), session: session).withBaseURL("https://\(host)/v1")
        let got = try await chunks(provider.stream(simpleRequest(.draft)))
        #expect(got == [.model("gpt-5-2026"), .text("Hi"), .text(" there"), .done])
        let sent = try #require(AIStubProtocol.requests(host).first)
        #expect(sent.url.path == "/v1/chat/completions")
        #expect(sent.header("authorization") == "Bearer sk-test")
        let body = try #require(sent.json)
        #expect(body["model"] as? String == "gpt-5")
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_completion_tokens"] as? Int == 100)
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages == [["role": "system", "content": "sys"], ["role": "user", "content": "hello"]])
    }

    @Test func compatibleWithoutKeyUsesMaxTokensAndItsModel() async throws {
        let host = "openai-compatible.test"
        let session = AIStubProtocol.session(host: host) { _ in sseResponse(openAISSE.replacingOccurrences(of: "gpt-5-2026", with: "llama3")) }
        let provider = try OpenAIProvider.compatible(baseURL: "https://\(host)/v1/", model: "llama3", session: session)
        // No key: no Authorization header.
        #expect(try await collectText(provider.stream(simpleRequest(.summarize))) == "Hi there")
        #expect(try await provider.test() == "llama3")
        let sent = AIStubProtocol.requests(host)
        #expect(sent.count == 2)
        #expect(sent.allSatisfy { $0.header("authorization") == nil })
        // Compatible servers only know `max_tokens`.
        for request in sent {
            let body = try #require(request.json)
            #expect(body["max_tokens"] != nil && body["max_completion_tokens"] == nil)
            #expect(body["model"] as? String == "llama3")
        }
    }

    @Test func compatibleRequiresURLAndModel() {
        #expect(throws: AIError.notConfigured("base URL")) { try OpenAIProvider.compatible(baseURL: "", model: "m") }
        #expect(throws: AIError.notConfigured("model")) { try OpenAIProvider.compatible(baseURL: "http://x/v1", model: " ") }
    }

    @Test func errors() async throws {
        let host = "openai-errors.test"
        let route: AIStubProtocol.Route = { request in
            request.header("authorization") == "Bearer bad" ? .reply(status: 401) : .reply(status: 429)
        }
        for (key, expected) in [("bad", AIError.unauthorized), ("slow", AIError.rateLimited(retryAfter: nil))] {
            let provider = OpenAIProvider.openAI(apiKey: APIKey(key), session: AIStubProtocol.session(host: host, route: route))
                .withBaseURL("https://\(host)/v1")
            await #expect(throws: expected) { try await collectText(provider.stream(simpleRequest(.draft))) }
        }
    }

    @Test func secretsAndContentStayOutOfDescriptions() {
        let key = APIKey("sk-very-secret")
        #expect(!"\(key) \(String(reflecting: key))".contains("very-secret"))
        #expect(!String(describing: Mirror(reflecting: key).children.map { "\($0.value)" }).contains("very-secret"))
        let request = AIRequest(
            task: .draft, system: "SYSTEM-TEXT", messages: [.user("PRIVATE EMAIL BODY")], maxTokens: 1
        )
        for text in ["\(request)", String(reflecting: request), "\(request.messages[0])"] {
            #expect(!text.contains("PRIVATE") && !text.contains("SYSTEM-TEXT"), Comment(rawValue: text))
        }
    }
}

@Suite("GNAI SSE parser")
struct SSEParserTests {
    @Test func parsesEventsSplitAnywhere() {
        let raw = Array("event: a\r\ndata: one\r\n\r\n: comment\ndata: x\ndata: y\n\ndata: ação\n\n".utf8)
        for cut in 0...raw.count {
            var parser = SSEParser()
            var events = parser.push(raw[..<cut])
            events += parser.push(raw[cut...])
            #expect(events.count == 3, Comment(rawValue: "cut \(cut)"))
            guard events.count == 3 else { continue }
            #expect(events[0] == SSEEvent(event: "a", data: "one"))
            #expect(events[1].data == "x\ny")
            #expect(events[2].data == "ação")
        }
    }
}
