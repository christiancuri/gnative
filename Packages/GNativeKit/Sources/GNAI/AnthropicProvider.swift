import Foundation

/// Anthropic: Messages API with SSE streaming, using the user's own key.
public struct AnthropicProvider: AIProvider {
    /// Model of the writing tasks.
    public static let defaultModel = "claude-sonnet-5-5"
    /// Model of the short tasks (summary, suggested replies).
    public static let defaultShortModel = "claude-haiku-5-5"
    private static let apiVersion = "2023-06-01"
    /// Beta header of fast mode.
    private static let fastModeBeta = "fast-mode-2026-02-01"

    private let apiKey: APIKey
    private var baseURL = "https://api.anthropic.com"
    private var model = AnthropicProvider.defaultModel
    private var shortModel = AnthropicProvider.defaultShortModel
    private var idleTimeout = AIHTTP.defaultIdleTimeout
    /// Capabilities from `/v1/models`; what is not here uses the built-in table.
    private var known: [String: ModelCaps] = [:]
    private let session: URLSession

    public init(apiKey: APIKey, session: URLSession = AISession.make()) {
        self.apiKey = apiKey
        self.session = session
    }

    /// Uses the capabilities of the live list (`ModelCatalog`) to decide what to send (effort, fast mode).
    public func withModelInfo(_ models: [ModelInfo]) -> AnthropicProvider {
        var copy = self
        copy.known = Dictionary(models.map { ($0.id, $0.caps) }, uniquingKeysWith: { first, _ in first })
        return copy
    }

    /// Another API root (tests with a fake server, proxies).
    public func withBaseURL(_ baseURL: String) -> AnthropicProvider {
        var copy = self
        var root = baseURL
        while root.hasSuffix("/") { root.removeLast() }
        copy.baseURL = root
        return copy
    }

    public func withModel(_ model: String) -> AnthropicProvider {
        var copy = self
        copy.model = model
        return copy
    }

    public func withShortModel(_ model: String) -> AnthropicProvider {
        var copy = self
        copy.shortModel = model
        return copy
    }

    public func withIdleTimeout(_ idle: Duration) -> AnthropicProvider {
        var copy = self
        copy.idleTimeout = idle
        return copy
    }

    private func model(for request: AIRequest) -> String { request.task.isShort ? shortModel : model }

    private func post(_ request: AIRequest, model: String, effort: Effort?, fast: Bool) -> URLRequest? {
        guard let url = URL(string: "\(baseURL)/v1/messages") else { return nil }
        var body: JSONObject = [
            "model": model,
            "max_tokens": request.maxTokens,
            "system": request.system,
            "messages": request.messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": true,
        ]
        if let effort { body["output_config"] = ["effort": effort.rawValue] }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue(apiKey.expose(), forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        if fast {
            body["speed"] = "fast"
            urlRequest.setValue(Self.fastModeBeta, forHTTPHeaderField: "anthropic-beta")
        }
        urlRequest.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return urlRequest
    }

    public func stream(_ request: AIRequest) -> AIStream {
        let model = model(for: request)
        let caps = known[model] ?? ModelTables.anthropic(model)
        // Effort and fast mode only go if the model accepts them; otherwise the API answers 400.
        let fast = request.fast && caps.fast
        let effort = request.effort.flatMap { caps.supportsEffort($0) ? $0 : nil }
        guard let primary = post(request, model: model, effort: effort, fast: fast) else {
            return .failing(.notConfigured("base URL"))
        }
        // On a fast-mode 429, the same request without `speed` (standard price and queue).
        let fallback = fast ? post(request, model: model, effort: effort, fast: false) : nil
        return AIHTTP.stream(session: session, request: primary, fallback: fallback, idle: idleTimeout, parser: AnthropicEventParser())
    }

    public func test() async throws(AIError) -> String {
        let probe = AIProbe.request()
        return try await AIProbe.run(stream(probe), fallback: model(for: probe))
    }
}

struct AnthropicEventParser: SSEEventParser {
    mutating func parse(_ event: SSEEvent) throws(AIError) -> [AIChunk] {
        guard !event.data.isEmpty else { return [] }
        guard let json = parseJSONObject(event.data) else { throw .badResponse("invalid JSON in SSE event") }
        switch json.string("type") {
        case "message_start": return Self.start(json.object("message"))
        case "content_block_delta":
            let delta = json.object("delta")
            guard delta?.string("type") == "text_delta", let text = delta?.string("text"), !text.isEmpty else { return [] }
            return [.text(text)]
        case "message_stop": return [.done]
        case "error": throw Self.mapError(json.object("error")?.string("type"))
        default: return []
        }
    }

    private static func start(_ message: JSONObject?) -> [AIChunk] {
        var out: [AIChunk] = []
        if let model = message?.string("model") { out.append(.model(model)) }
        switch message?.object("usage")?.string("speed") {
        case "fast": out.append(.speed(.fast))
        case "standard": out.append(.speed(.standard))
        default: break
        }
        return out
    }

    private static func mapError(_ type: String?) -> AIError {
        switch type {
        case "authentication_error", "permission_error": .unauthorized
        case "rate_limit_error": .rateLimited(retryAfter: nil)
        case "overloaded_error": .http(529)
        default: .badResponse("the provider reported an error")
        }
    }
}
