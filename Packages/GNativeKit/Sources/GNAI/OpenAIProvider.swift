import Foundation

/// OpenAI and compatible servers (Ollama, LM Studio, OpenRouter, Groq): Chat Completions with streaming.
public struct OpenAIProvider: AIProvider {
    /// Default model of the writing tasks on OpenAI (change with `withModel`).
    public static let defaultModel = "gpt-5"
    /// Default model of the short tasks on OpenAI.
    public static let defaultShortModel = "gpt-5-mini"

    private enum Flavor { case openAI, compatible }

    private let flavor: Flavor
    private let apiKey: APIKey?
    private var baseURL: String
    private var model: String
    private var shortModel: String
    private var idleTimeout = AIHTTP.defaultIdleTimeout
    private let session: URLSession

    private init(flavor: Flavor, apiKey: APIKey?, baseURL: String, model: String, shortModel: String, session: URLSession) {
        self.flavor = flavor
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.model = model
        self.shortModel = shortModel
        self.session = session
    }

    private static func trimmed(_ url: String) -> String {
        var root = url
        while root.hasSuffix("/") { root.removeLast() }
        return root
    }

    /// OpenAI proper, with a key.
    public static func openAI(apiKey: APIKey, session: URLSession = AISession.make()) -> OpenAIProvider {
        OpenAIProvider(
            flavor: .openAI, apiKey: apiKey, baseURL: "https://api.openai.com/v1", model: defaultModel, shortModel: defaultShortModel,
            session: session
        )
    }

    /// A compatible server: base URL (with the `/v1`, like `http://localhost:11434/v1`), model and optional key.
    ///
    /// - Throws: `AIError.notConfigured` if the URL or the model are empty.
    public static func compatible(
        baseURL: String, model: String, apiKey: APIKey? = nil, session: URLSession = AISession.make()
    ) throws(AIError) -> OpenAIProvider {
        if baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw .notConfigured("base URL") }
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw .notConfigured("model") }
        return OpenAIProvider(
            flavor: .compatible, apiKey: apiKey, baseURL: trimmed(baseURL), model: model, shortModel: model, session: session
        )
    }

    /// Another API root (tests with a fake server).
    public func withBaseURL(_ baseURL: String) -> OpenAIProvider {
        var copy = self
        copy.baseURL = Self.trimmed(baseURL)
        return copy
    }

    /// Changes the writing model (on a compatible server also the short one, unless `withShortModel` follows).
    public func withModel(_ model: String) -> OpenAIProvider {
        var copy = self
        if flavor == .compatible { copy.shortModel = model }
        copy.model = model
        return copy
    }

    public func withShortModel(_ model: String) -> OpenAIProvider {
        var copy = self
        copy.shortModel = model
        return copy
    }

    public func withIdleTimeout(_ idle: Duration) -> OpenAIProvider {
        var copy = self
        copy.idleTimeout = idle
        return copy
    }

    private func model(for request: AIRequest) -> String { request.task.isShort ? shortModel : model }

    public func stream(_ request: AIRequest) -> AIStream {
        guard let url = URL(string: "\(baseURL)/chat/completions") else {
            return .failing(.notConfigured("base URL"))
        }
        let model = model(for: request)
        var messages: [JSONObject] = [["role": "system", "content": request.system]]
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        var body: JSONObject = ["model": model, "messages": messages, "stream": true]
        // OpenAI refuses `max_tokens` on the new models; compatible servers still only know it.
        body[flavor == .openAI ? "max_completion_tokens" : "max_tokens"] = request.maxTokens
        // `reasoning_effort` only on OpenAI reasoning models; compatible ones may refuse the field.
        if flavor == .openAI, let effort = request.effort, modelCaps(.openAI, model).supportsEffort(effort) {
            body["reasoning_effort"] = effort.rawValue
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        if let apiKey { urlRequest.setValue("Bearer \(apiKey.expose())", forHTTPHeaderField: "Authorization") }
        urlRequest.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return AIHTTP.stream(session: session, request: urlRequest, fallback: nil, idle: idleTimeout, parser: OpenAIEventParser())
    }

    public func test() async throws(AIError) -> String {
        let probe = AIProbe.request()
        return try await AIProbe.run(stream(probe), fallback: model(for: probe))
    }
}

struct OpenAIEventParser: SSEEventParser {
    private var modelSent = false

    mutating func parse(_ event: SSEEvent) throws(AIError) -> [AIChunk] {
        let data = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
        if data.isEmpty { return [] }
        if data == "[DONE]" { return [.done] }
        guard let json = parseJSONObject(data) else { throw .badResponse("invalid JSON in SSE event") }
        if let error = json.object("error") {
            switch error.string("code") ?? error.string("type") {
            case "invalid_api_key": throw .unauthorized
            case "rate_limit_exceeded", "insufficient_quota": throw .rateLimited(retryAfter: nil)
            default: throw .badResponse("the provider reported an error")
            }
        }
        var out: [AIChunk] = []
        if !modelSent, let model = json.string("model"), !model.isEmpty {
            modelSent = true
            out.append(.model(model))
        }
        let delta = ((json.array("choices")?.first as? JSONObject)?.object("delta"))
        if let text = delta?.string("content"), !text.isEmpty { out.append(.text(text)) }
        return out
    }
}
