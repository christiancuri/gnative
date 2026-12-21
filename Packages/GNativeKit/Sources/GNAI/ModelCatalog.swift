import Foundation

/// Which list to ask for.
public struct ListConfig: Sendable {
    public var kind: ProviderKind
    /// API root; nil uses the official one. Required for `.openAICompatible` (with the `/v1`).
    public var baseURL: String?
    public var apiKey: APIKey?
    /// Codex's models file (`models_cache.json`); nil uses `$CODEX_HOME` or `~/.codex`.
    public var codexModelsFile: URL?

    public init(kind: ProviderKind, baseURL: String? = nil, apiKey: APIKey? = nil, codexModelsFile: URL? = nil) {
        self.kind = kind
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.codexModelsFile = codexModelsFile
    }
}

/// Where the list came from.
public enum ModelSource: Equatable, Sendable {
    /// The server's answer, now.
    case live
    /// The server's answer stored less than the cache validity ago.
    case cached
    /// The built-in list (no network, server error or a provider without a listing).
    case staticList
}

/// The result of `ModelCatalog.models`.
public struct ModelList: Equatable, Sendable {
    public var models: [ModelInfo]
    public var source: ModelSource
}

/// Model lists per provider, with an in-memory cache and a static fallback. The listing never fails for the caller: with no network
/// or a server error, `source` is `.staticList` and `models` is the built-in list (empty for providers without a known list,
/// where the UI keeps a free text field).
public actor ModelCatalog {
    private struct Key: Hashable {
        var kind: ProviderKind
        var base: String
    }

    private static let listTimeout: Duration = .seconds(15)
    private static let maxPages = 10

    private let session: URLSession
    private let ttl: Duration
    private var cache: [Key: (at: ContinuousClock.Instant, models: [ModelInfo])] = [:]

    public init(ttl: Duration = .seconds(3600), session: URLSession = AISession.make()) {
        self.ttl = ttl
        self.session = session
    }

    /// Forgets the stored list (for example when the key changes).
    public func clear() { cache.removeAll() }

    /// The provider's model list. `refresh` skips the cache ("Refresh" button).
    public func models(_ config: ListConfig, refresh: Bool = false) async -> ModelList {
        switch config.kind {
        case .claudeCLI:
            return ModelList(models: ModelTables.claudeCLIModels(), source: .staticList)
        case .codexCLI:
            let file = config.codexModelsFile ?? Self.defaultCodexFile()
            return ModelList(models: file.map(Self.codexModels) ?? [Self.codexDefaultEntry()], source: .staticList)
        default: break
        }
        var base = config.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        while base.hasSuffix("/") { base.removeLast() }
        let key = Key(kind: config.kind, base: base)
        if !refresh, let hit = cache[key], ContinuousClock.now - hit.at < ttl {
            return ModelList(models: hit.models, source: .cached)
        }
        if let models = try? await fetch(config, base: base.isEmpty ? nil : base), !models.isEmpty {
            cache[key] = (ContinuousClock.now, models)
            return ModelList(models: models, source: .live)
        }
        let fallback: [ModelInfo] = switch config.kind {
        case .anthropic: ModelTables.staticAnthropic()
        case .openAI: ModelTables.staticOpenAI()
        default: []
        }
        return ModelList(models: fallback, source: .staticList)
    }

    // MARK: - Fetching

    private func fetch(_ config: ListConfig, base: String?) async throws(AIError) -> [ModelInfo] {
        switch config.kind {
        case .anthropic:
            guard let key = config.apiKey else { throw .unauthorized }
            let root = base ?? "https://api.anthropic.com"
            var models: [ModelInfo] = []
            var after: String?
            for _ in 0..<Self.maxPages {
                var urlText = "\(root)/v1/models?limit=100"
                if let after { urlText += "&after_id=\(after)" }
                guard let url = URL(string: urlText) else { throw .notConfigured("base URL") }
                var request = URLRequest(url: url)
                request.setValue(key.expose(), forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                let page = try await AIHTTP.getJSON(session, request, timeout: Self.listTimeout)
                models += Self.parseAnthropicPage(page)
                after = page.string("last_id")
                if page.bool("has_more") != true || after == nil { break }
            }
            return models
        case .openAI, .openAICompatible:
            let isOpenAI = config.kind == .openAI
            guard let root = base ?? (isOpenAI ? "https://api.openai.com/v1" : nil) else { throw .notConfigured("base URL") }
            guard let url = URL(string: "\(root)/models") else { throw .notConfigured("base URL") }
            var request = URLRequest(url: url)
            if let key = config.apiKey { request.setValue("Bearer \(key.expose())", forHTTPHeaderField: "Authorization") }
            let page = try await AIHTTP.getJSON(session, request, timeout: Self.listTimeout)
            return Self.parseOpenAIPage(page, filterChat: isOpenAI, kind: config.kind)
        case .claudeCLI, .codexCLI:
            return []
        }
    }

    /// Effort levels `/v1/models` reports; nil when it does not say (the table is used).
    static func liveEffort(_ capabilities: JSONObject?) -> [Effort]? {
        guard let effort = capabilities?.object("effort") else { return nil }
        let levels = ModelTables.allEfforts.compactMap { level -> (Effort, Bool)? in
            effort.object(level.rawValue)?.bool("supported").map { (level, $0) }
        }
        if !levels.isEmpty { return levels.filter(\.1).map(\.0) }
        return effort.bool("supported") == false ? [] : nil
    }

    static func parseAnthropicPage(_ page: JSONObject) -> [ModelInfo] {
        (page.array("data") ?? []).compactMap { item -> ModelInfo? in
            guard let model = item as? JSONObject, let id = model.string("id"), !id.isEmpty else { return nil }
            var caps = ModelTables.anthropic(id)
            if let levels = liveEffort(model.object("capabilities")) {
                if levels.isEmpty { caps.defaultEffort = nil }
                caps.effortLevels = levels
            }
            return ModelInfo(id: id, displayName: model.string("display_name") ?? id, caps: caps)
        }
    }

    /// Chat models only: embeddings, audio, image, moderation and the like are out.
    static func isOpenAIChatModel(_ id: String) -> Bool {
        let chat = ["gpt-", "chatgpt-", "o1", "o3", "o4"].contains(where: id.hasPrefix)
        let other = [
            "embedding", "whisper", "tts", "dall-e", "moderation", "transcribe", "audio", "realtime", "image", "search", "instruct",
            "davinci", "babbage",
        ]
        return chat && !other.contains(where: id.contains)
    }

    static func parseOpenAIPage(_ page: JSONObject, filterChat: Bool, kind: ProviderKind) -> [ModelInfo] {
        let ids = (page.array("data") ?? []).compactMap { ($0 as? JSONObject)?.string("id") }.filter { !$0.isEmpty }
        let kept = ids.filter { !filterChat || isOpenAIChatModel($0) }
        return Set(kept).sorted().map { ModelInfo(id: $0, displayName: $0, caps: modelCaps(kind, $0)) }
    }

    // MARK: - Codex

    static func codexDefaultEntry() -> ModelInfo {
        ModelInfo(id: "", displayName: "Default (Codex setting)", caps: ModelCaps())
    }

    static func defaultCodexFile() -> URL? {
        let environment = ProcessInfo.processInfo.environment
        let home = environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? environment["HOME"].map { URL(fileURLWithPath: $0).appendingPathComponent(".codex") }
        return home?.appendingPathComponent("models_cache.json")
    }

    /// The Codex list comes from the models file the CLI itself keeps (only those with `list` visibility).
    static func codexModels(_ file: URL) -> [ModelInfo] {
        var out = [ModelInfo(id: "", displayName: codexDefaultEntry().displayName, caps: ModelTables.codex())]
        guard let data = try? Data(contentsOf: file), let root = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject else {
            return out
        }
        for item in root.array("models") ?? [] {
            guard let model = item as? JSONObject, model.string("visibility").map({ $0 == "list" }) ?? true,
                  let id = model.string("slug"), !id.isEmpty else { continue }
            let levels = (model.array("supported_reasoning_levels") ?? []).compactMap { level in
                (level as? JSONObject)?.string("effort").flatMap(Effort.init(rawValue:))
            }
            let caps = ModelCaps(
                effortLevels: levels, defaultEffort: model.string("default_reasoning_level").flatMap(Effort.init(rawValue:)), fast: false
            )
            out.append(ModelInfo(id: id, displayName: model.string("display_name") ?? id, caps: caps))
        }
        return out
    }
}
