import Foundation
@testable import GNAI
import Testing

@Suite("GNAI model tables")
struct ModelTableTests {
    @Test func anthropicTables() {
        let opus = ModelTables.anthropic("claude-opus-5-5")
        #expect(opus.effortLevels == ModelTables.allEfforts)
        #expect(opus.defaultEffort == .medium)
        #expect(opus.fast)
        // A date suffix changes nothing, but "claude-opus-5" does not match "claude-opus-5-5".
        #expect(ModelTables.anthropic("claude-opus-5-5-20260101").fast)
        #expect(ModelTables.anthropic("claude-opus-5").fast)
        #expect(!ModelTables.anthropic("claude-sonnet-5-5").fast)
        #expect(ModelTables.anthropic("claude-sonnet-5-5").defaultEffort == .high)
        #expect(ModelTables.anthropic("claude-haiku-4-5-20251001").effortLevels.isEmpty)
        #expect(ModelTables.anthropic("unknown-model").effortLevels.isEmpty)
        for id in ["claude-sonnet-4-6", "claude-opus-4-6"] {
            #expect(ModelTables.anthropic(id).effortLevels == ModelTables.noXHighEfforts, Comment(rawValue: id))
            #expect(ModelTables.anthropic(id).defaultEffort == .high)
        }
        #expect(ModelTables.anthropic("claude-opus-4-5").effortLevels == ModelTables.basicEfforts)
        for id in ["claude-opus-4-7", "claude-opus-4-8", "claude-fable-5", "claude-fable-5-1", "claude-opus-5", "claude-sonnet-5", "claude-haiku-5-5"] {
            #expect(ModelTables.anthropic(id).effortLevels == ModelTables.allEfforts, Comment(rawValue: id))
        }
        for id in ["claude-sonnet-4-5", "claude-haiku-4-5"] {
            #expect(ModelTables.anthropic(id).effortLevels.isEmpty, Comment(rawValue: id))
        }
        #expect(ModelTables.anthropic("claude-opus-4-8").fast)
        #expect(!ModelTables.anthropic("claude-opus-4-7").fast)
    }

    @Test func claudeCLINeverOffersFast() {
        #expect(!modelCaps(.claudeCLI, "opus").fast)
        #expect(modelCaps(.claudeCLI, "opus").supportsEffort(.max))
        #expect(modelCaps(.claudeCLI, "claude-haiku-4-5").effortLevels.isEmpty)
    }

    @Test func openAIReasoningModelsOnly() {
        #expect(modelCaps(.openAI, "gpt-5-mini").supportsEffort(.minimal))
        #expect(modelCaps(.openAI, "o3").supportsEffort(.high))
        #expect(!modelCaps(.openAI, "o3").supportsEffort(.minimal))
        #expect(modelCaps(.openAI, "gpt-4o").effortLevels.isEmpty)
        #expect(modelCaps(.openAICompatible, "llama3").effortLevels.isEmpty)
    }

    @Test func chatFilter() {
        for id in ["gpt-5", "gpt-4o-mini", "o3", "chatgpt-4o-latest"] {
            #expect(ModelCatalog.isOpenAIChatModel(id), Comment(rawValue: id))
        }
        let others = [
            "text-embedding-3-small", "whisper-1", "gpt-4o-transcribe", "gpt-image-1", "dall-e-3", "gpt-4o-realtime-preview",
            "gpt-3.5-turbo-instruct", "omni-moderation-latest",
        ]
        for id in others {
            #expect(!ModelCatalog.isOpenAIChatModel(id), Comment(rawValue: id))
        }
    }

    @Test func liveEffortParsing() {
        let some: JSONObject = ["effort": ["low": ["supported": true], "high": ["supported": true], "max": ["supported": false]]]
        #expect(ModelCatalog.liveEffort(some) == [.low, .high])
        #expect(ModelCatalog.liveEffort(["effort": ["supported": false]]) == [])
        #expect(ModelCatalog.liveEffort([:]) == nil)
        #expect(ModelCatalog.liveEffort(["effort": ["supported": true]]) == nil)
    }

    @Test func noLevelLeaksIntoAProviderThatRejectsIt() {
        let ids = ["claude-opus-5-5", "claude-sonnet-4-6", "claude-haiku-4-5", "opus", "", "gpt-5", "o3", "llama3"]
        for id in ids {
            for kind in [ProviderKind.anthropic, .claudeCLI, .codexCLI] {
                let levels = modelCaps(kind, id).effortLevels
                #expect(!levels.contains(.minimal) && !levels.contains(.ultra), Comment(rawValue: "\(kind) \(id)"))
            }
            let openAI = modelCaps(.openAI, id).effortLevels
            #expect(openAI.allSatisfy { ModelTables.basicEfforts.contains($0) || $0 == .minimal }, Comment(rawValue: "openai \(id)"))
        }
        // The levels of Anthropic's /v1/models can only be the five of the API, even if the server lists another.
        let hostile: JSONObject = ["effort": ["minimal": ["supported": true], "ultra": ["supported": true], "low": ["supported": true]]]
        #expect(ModelCatalog.liveEffort(hostile) == [.low])
    }

    @Test func selectionDefaultsAndTasks() {
        let selection = ModelSelection.defaults(.anthropic)
        #expect(selection.model(for: .draft) == "claude-sonnet-5-5")
        #expect(selection.model(for: .summarize) == "claude-haiku-5-5")
        #expect(selection.model(for: .moreIdeas) == "claude-haiku-5-5")
    }
}

private let anthropicPage2 = """
{"data": [{"id": "claude-haiku-4-5-20251001", "display_name": "Claude Haiku 4.5"}], "has_more": false, "last_id": "claude-haiku-4-5-20251001"}
"""

private let anthropicPage1 = """
{"data": [{"id": "claude-opus-5-5", "display_name": "Claude Opus 5.5",
 "capabilities": {"effort": {"low": {"supported": true}, "medium": {"supported": true}, "high": {"supported": false}}}}],
 "has_more": true, "last_id": "claude-opus-5-5"}
"""

private func jsonReply(_ body: String, status: Int = 200) -> AIStubBehavior {
    .reply(status: status, headers: ["Content-Type": "application/json"], body: body)
}

@Suite("GNAI model catalog")
struct ModelCatalogTests {
    @Test func anthropicListsAllPagesWithDisplayNamesCapsAndCache() async throws {
        let host = "catalog-anthropic.test"
        let session = AIStubProtocol.session(host: host) { request in
            request.url.query?.contains("after_id=claude-opus-5-5") == true ? jsonReply(anthropicPage2) : jsonReply(anthropicPage1)
        }
        let catalog = ModelCatalog(session: session)
        let config = ListConfig(kind: .anthropic, baseURL: "https://\(host)", apiKey: APIKey("sk-ant-test"))
        let list = await catalog.models(config)
        #expect(list.source == .live)
        #expect(list.models.count == 2)
        guard list.models.count == 2 else { return }
        #expect(list.models[0].displayName == "Claude Opus 5.5")
        // The server's capabilities beat the built-in table.
        #expect(list.models[0].caps.effortLevels == [.low, .medium])
        #expect(list.models[0].caps.fast)
        #expect(list.models[1].caps.effortLevels.isEmpty)
        let first = try #require(AIStubProtocol.requests(host).first)
        #expect(first.header("x-api-key") == "sk-ant-test")
        #expect(first.header("anthropic-version") == "2023-06-01")
        // Second call: cache, no network.
        #expect(await catalog.models(config).source == .cached)
        #expect(AIStubProtocol.requests(host).count == 2)
        // "Refresh": back to the server (2 more pages).
        #expect(await catalog.models(config, refresh: true).source == .live)
        #expect(AIStubProtocol.requests(host).count == 4)
    }

    @Test func anthropicFallsBackToTheStaticList() async throws {
        let host = "catalog-fallback.test"
        let session = AIStubProtocol.session(host: host) { _ in .reply(status: 500) }
        let catalog = ModelCatalog(session: session)
        let down = AIStubProtocol.session(host: "catalog-down.test") { _ in .failure(.cannotConnectToHost) }
        let downCatalog = ModelCatalog(session: down)
        for (catalog, base) in [(catalog, host), (downCatalog, "catalog-down.test")] {
            let config = ListConfig(kind: .anthropic, baseURL: "https://\(base)", apiKey: APIKey("k"))
            let list = await catalog.models(config, refresh: true)
            #expect(list.source == .staticList)
            #expect(list.models.map(\.id) == [
                "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-1", "claude-opus-5", "claude-sonnet-5",
            ])
            #expect(list.models.first?.displayName == "Claude Opus 5.5")
        }
        // Without a key the server is not even asked.
        let before = AIStubProtocol.requests(host).count
        let none = ListConfig(kind: .anthropic, baseURL: "https://\(host)")
        #expect(await catalog.models(none, refresh: true).source == .staticList)
        #expect(AIStubProtocol.requests(host).count == before)
    }

    @Test func openAIListsOnlyChatModelsAndCompatibleListsEverything() async throws {
        let host = "catalog-openai.test"
        let session = AIStubProtocol.session(host: host) { request in
            if request.url.path == "/local/models" { return jsonReply("{\"data\": [{\"id\": \"llama3.2:3b\"}, {\"id\": \"qwen3\"}]}") }
            return jsonReply("""
            {"data": [{"id": "text-embedding-3-small"}, {"id": "gpt-5"}, {"id": "whisper-1"},
                      {"id": "o3"}, {"id": "gpt-4o-mini"}, {"id": "dall-e-3"}]}
            """)
        }
        let catalog = ModelCatalog(session: session)
        let openAI = ListConfig(kind: .openAI, baseURL: "https://\(host)/v1", apiKey: APIKey("sk-test"))
        let list = await catalog.models(openAI)
        #expect(list.source == .live)
        #expect(list.models.map(\.id) == ["gpt-4o-mini", "gpt-5", "o3"])
        #expect(list.models[1].caps.supportsEffort(.minimal))
        #expect(list.models[0].caps.effortLevels.isEmpty)
        #expect(AIStubProtocol.requests(host).first?.header("authorization") == "Bearer sk-test")

        let compatible = ListConfig(kind: .openAICompatible, baseURL: "https://\(host)/local/")
        let local = await catalog.models(compatible)
        #expect(local.source == .live)
        #expect(local.models.count == 2)
        #expect(local.models[0].caps.effortLevels.isEmpty)

        // A compatible server that is down, or without a URL: an empty list (the UI keeps the free field).
        let downSession = AIStubProtocol.session(host: "catalog-local-down.test") { _ in .failure(.cannotConnectToHost) }
        let downCatalog = ModelCatalog(session: downSession)
        for config in [
            ListConfig(kind: .openAICompatible, baseURL: "https://catalog-local-down.test/v1"), ListConfig(kind: .openAICompatible),
        ] {
            let empty = await downCatalog.models(config, refresh: true)
            #expect(empty.source == .staticList)
            #expect(empty.models.isEmpty)
        }
    }

    @Test func cliLists() async throws {
        let catalog = ModelCatalog()
        let claude = await catalog.models(ListConfig(kind: .claudeCLI))
        #expect(claude.models.first?.displayName == "Default (CLI setting)")
        #expect(claude.models.first?.id == "")
        let ids = claude.models.map(\.id)
        #expect(ids.contains("opus") && ids.contains("claude-sonnet-5-5"))
        #expect(claude.models.allSatisfy { !$0.caps.fast })

        let dir = TempDirectory()
        let file = dir.path("models_cache.json")
        try Data("""
        {"models": [
          {"slug": "m-one", "display_name": "M One", "visibility": "list", "default_reasoning_level": "low",
           "supported_reasoning_levels": [{"effort": "low"}, {"effort": "high"}]},
          {"slug": "m-hidden", "visibility": "hide"}
        ]}
        """.utf8).write(to: file)
        let codex = await catalog.models(ListConfig(kind: .codexCLI, codexModelsFile: file))
        #expect(codex.models.count == 2, "default entry plus the listed model")
        #expect(codex.models.last?.displayName == "M One")
        #expect(codex.models.last?.caps.effortLevels == [.low, .high])
        #expect(codex.models.last?.caps.defaultEffort == .low)
        // Missing file: only the default.
        let missing = await catalog.models(ListConfig(kind: .codexCLI, codexModelsFile: dir.path("nope.json")))
        #expect(missing.models.count == 1)
    }
}

private func anthropicStream(speed: String) -> String {
    "event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"speed\":\"\(speed)\"}}}\n\n"
        + "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"ok\"}}\n\n"
        + "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"
}

@Suite("GNAI effort and fast mode in the request body")
struct EffortBodyTests {
    private func provider(_ host: String, model: String, route: @escaping AIStubProtocol.Route) -> AnthropicProvider {
        AnthropicProvider(apiKey: APIKey("k"), session: AIStubProtocol.session(host: host, route: route))
            .withBaseURL("https://\(host)").withModel(model)
    }

    @Test func anthropicBodyHasEffortAndSpeedOnlyWhenChosenAndSupported() async throws {
        let host = "effort-body.test"
        let route: AIStubProtocol.Route = { _ in sseResponse(anthropicStream(speed: "standard")) }
        func run(_ model: String, _ request: AIRequest) async throws {
            _ = try await collectText(provider(host, model: model, route: route).stream(request))
        }
        let draft = simpleRequest(.draft)
        // Nothing chosen: no `output_config`, no `speed`, no beta.
        try await run("claude-opus-5-5", draft)
        // Effort and fast on a model that takes both.
        try await run("claude-opus-5-5", draft.withEffort(.xhigh).withFast(true))
        // Sonnet: takes effort, not fast.
        try await run("claude-sonnet-5-5", draft.withEffort(.max).withFast(true))
        // Haiku 4.5: neither.
        try await run("claude-haiku-4-5", draft.withEffort(.high).withFast(true))
        // A level the model lacks (xhigh on Sonnet 4.6) is dropped.
        try await run("claude-sonnet-4-6", draft.withEffort(.xhigh))

        let sent = AIStubProtocol.requests(host)
        #expect(sent.count == 5)
        guard sent.count == 5 else { return }
        #expect(sent[0].json?["output_config"] == nil && sent[0].json?["speed"] == nil)
        #expect(sent[0].header("anthropic-beta") == nil)
        #expect((sent[1].json?["output_config"] as? [String: String]) == ["effort": "xhigh"])
        #expect(sent[1].json?["speed"] as? String == "fast")
        #expect(sent[1].header("anthropic-beta") == "fast-mode-2026-02-01")
        #expect((sent[2].json?["output_config"] as? [String: String]) == ["effort": "max"])
        #expect(sent[2].json?["speed"] == nil && sent[2].header("anthropic-beta") == nil)
        #expect(sent[3].json?["output_config"] == nil && sent[3].json?["speed"] == nil && sent[3].header("anthropic-beta") == nil)
        #expect(sent[4].json?["output_config"] == nil)
        // `thinking` is never sent.
        #expect(sent.allSatisfy { $0.json?["thinking"] == nil })
    }

    @Test func liveCapabilitiesOverrideTheTableForTheRequest() async throws {
        let host = "effort-live.test"
        let info = ModelInfo(
            id: "claude-future-9", displayName: "Future", caps: ModelCaps(effortLevels: [.low, .ultra], defaultEffort: nil, fast: false)
        )
        let session = AIStubProtocol.session(host: host) { _ in sseResponse(anthropicStream(speed: "standard")) }
        let provider = AnthropicProvider(apiKey: APIKey("k"), session: session).withBaseURL("https://\(host)")
            .withModel("claude-future-9").withModelInfo([info])
        _ = try await collectText(provider.stream(simpleRequest(.draft).withEffort(.low)))
        #expect((AIStubProtocol.requests(host)[0].json?["output_config"] as? [String: String]) == ["effort": "low"])
    }

    @Test func fast429RetriesAtStandardSpeedAndReportsIt() async throws {
        let host = "effort-429.test"
        let provider = provider(host, model: "claude-opus-5-5") { request in
            request.json?["speed"] as? String == "fast"
                ? .reply(status: 429, headers: ["Retry-After": "1"]) : sseResponse(anthropicStream(speed: "standard"))
        }
        var got: [AIChunk] = []
        for try await chunk in provider.stream(simpleRequest(.draft).withEffort(.high).withFast(true)) { got.append(chunk) }
        #expect(got == [.speed(.fellBackToStandard), .model("claude-opus-5-5"), .speed(.standard), .text("ok"), .done])
        let sent = AIStubProtocol.requests(host)
        #expect(sent.count == 2)
        guard sent.count == 2 else { return }
        #expect(sent[0].json?["speed"] as? String == "fast")
        #expect(sent[1].json?["speed"] == nil, "retry must drop speed")
        #expect(sent[1].header("anthropic-beta") == nil, "retry must drop the beta header")
        // The effort stays in the repeated request.
        #expect((sent[1].json?["output_config"] as? [String: String]) == ["effort": "high"])
    }

    @Test func aStandard429IsNotRetriedAndFastUsageIsReported() async throws {
        let host = "effort-standard-429.test"
        let limited = provider(host, model: "claude-opus-5-5") { _ in .reply(status: 429) }
        await #expect(throws: AIError.rateLimited(retryAfter: nil)) { try await collectText(limited.stream(simpleRequest(.draft))) }
        #expect(AIStubProtocol.requests(host).count == 1)

        let fastHost = "effort-fast-usage.test"
        let fast = provider(fastHost, model: "claude-opus-5-5") { _ in sseResponse(anthropicStream(speed: "fast")) }
        var got: [AIChunk] = []
        for try await chunk in fast.stream(simpleRequest(.draft).withFast(true)) { got.append(chunk) }
        #expect(got.contains(.speed(.fast)))
    }

    @Test func openAISendsReasoningEffortOnlyForReasoningModels() async throws {
        let host = "effort-openai.test"
        let done = "data: {\"model\":\"m\",\"choices\":[{\"delta\":{\"content\":\"ok\"}}]}\n\ndata: [DONE]\n\n"
        let session = AIStubProtocol.session(host: host) { _ in sseResponse(done) }
        let base = "https://\(host)/v1"
        func make(_ model: String) -> OpenAIProvider {
            OpenAIProvider.openAI(apiKey: APIKey("k"), session: session).withBaseURL(base).withModel(model)
        }
        let minimal = simpleRequest(.draft).withEffort(.minimal)
        _ = try await collectText(make("gpt-5").stream(minimal))
        _ = try await collectText(make("gpt-4o").stream(minimal))
        _ = try await collectText(make("gpt-5").stream(simpleRequest(.draft)))
        // Compatible: never.
        let compatible = try OpenAIProvider.compatible(baseURL: base, model: "gpt-5", session: session)
        _ = try await collectText(compatible.stream(minimal))
        let sent = AIStubProtocol.requests(host)
        #expect(sent.count == 4)
        guard sent.count == 4 else { return }
        #expect(sent[0].json?["reasoning_effort"] as? String == "minimal")
        for request in sent.dropFirst() { #expect(request.json?["reasoning_effort"] == nil) }
    }
}
