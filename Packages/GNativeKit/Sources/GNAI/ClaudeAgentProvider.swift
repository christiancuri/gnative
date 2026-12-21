import Foundation

/// Claude agent: the user's `claude` CLI in non-interactive mode (`-p`, `stream-json`), without tools. Uses the user's subscription, no key.
public struct ClaudeAgentProvider: AIProvider {
    static let cli = "claude"

    private let program: URL
    private var model = AnthropicProvider.defaultModel
    private var shortModel = AnthropicProvider.defaultShortModel
    private var defaultEffort: Effort?
    private var idleTimeout = CLIRunner.defaultIdleTimeout
    private var totalTimeout = CLIRunner.defaultTotalTimeout
    private var searchDirs: @Sendable () async -> [URL] = { await AgentSearch.shared.defaultSearchDirs() }

    public init(program: URL) { self.program = program }

    /// Looks for `claude` (manual path, `PATH`, login shell, usual folders); nil when it is not there.
    public static func locate(search: AgentSearch = .shared) async -> ClaudeAgentProvider? {
        (try? await search.resolveAgent(.claude)).map(ClaudeAgentProvider.init(program:))
    }

    public func withModel(_ model: String) -> ClaudeAgentProvider {
        var copy = self
        copy.model = model
        return copy
    }

    /// The effort for requests that do not set one (only passed when the model supports it).
    public func withDefaultEffort(_ effort: Effort?) -> ClaudeAgentProvider {
        var copy = self
        copy.defaultEffort = effort
        return copy
    }

    public func withShortModel(_ model: String) -> ClaudeAgentProvider {
        var copy = self
        copy.shortModel = model
        return copy
    }

    public func withTimeouts(idle: Duration, total: Duration) -> ClaudeAgentProvider {
        var copy = self
        copy.idleTimeout = idle
        copy.totalTimeout = total
        return copy
    }

    /// The folders for the child's `PATH` (tests pass fixed ones to skip the login shell).
    public func withSearchDirs(_ dirs: [URL]) -> ClaudeAgentProvider {
        var copy = self
        copy.searchDirs = { dirs }
        return copy
    }

    private func model(for request: AIRequest) -> String { request.task.isShort ? shortModel : model }

    public func stream(_ request: AIRequest) -> AIStream {
        let model = model(for: request)
        // `--safe-mode` turns off CLAUDE.md, hooks, MCP, skills and plugins; `--tools ""` removes every tool (nothing from disk); the cwd
        // is an empty temporary directory. No `--bare`: it ignores the subscription login.
        var arguments = [
            "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--safe-mode", "--tools", "",
            "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence", "--permission-mode", "dontAsk",
            "--model", model, "--system-prompt", request.system,
        ]
        // `claude --help`: `--effort <low|medium|high|xhigh|max>`. There is no fast mode flag.
        if let effort = request.effort ?? defaultEffort, modelCaps(.claudeCLI, model).supportsEffort(effort) {
            arguments += ["--effort", effort.rawValue]
        }
        let spec = CLISpec(
            cli: Self.cli, program: program, arguments: arguments, stdin: cliTranscript(request),
            environmentRemove: ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN"], trailingArguments: { _ in [] }, searchDirs: searchDirs,
            idleTimeout: idleTimeout, totalTimeout: totalTimeout
        )
        return CLIRunner.stream(spec, parser: ClaudeLineParser())
    }

    public func test() async throws(AIError) -> String {
        let probe = AIProbe.request()
        return try await AIProbe.run(stream(probe), fallback: model(for: probe))
    }
}

struct ClaudeLineParser: CLILineParser {
    private var sawPartial = false
    private var emittedText = false

    mutating func parse(_ line: String) throws(AIError) -> [AIChunk] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // Lines that are not JSON (warnings) are ignored.
        guard !trimmed.isEmpty, let json = parseJSONObject(trimmed) else { return [] }
        switch json.string("type") {
        case "system" where json.string("subtype") == "init":
            return json.string("model").map { [.model($0)] } ?? []
        case "stream_event":
            let event = json.object("event")
            let delta = event?.object("delta")
            guard event?.string("type") == "content_block_delta", delta?.string("type") == "text_delta" else { return [] }
            sawPartial = true
            guard let text = delta?.string("text"), !text.isEmpty else { return [] }
            emittedText = true
            return [.text(text)]
        case "assistant" where !sawPartial:
            // Without partial messages the text comes whole in the `assistant` event.
            let blocks = (json.object("message")?.array("content") ?? []).compactMap { $0 as? JSONObject }
            let text = blocks.filter { $0.string("type") == "text" }.compactMap { $0.string("text") }.joined()
            if text.isEmpty { return [] }
            emittedText = true
            return [.text(text)]
        case "result":
            if json.bool("is_error") == true { throw Self.mapResultError(json.string("result") ?? "") }
            var out: [AIChunk] = []
            if !emittedText, let text = json.string("result"), !text.isEmpty { out.append(.text(text)) }
            out.append(.done)
            return out
        default:
            return []
        }
    }

    static func mapResultError(_ message: String) -> AIError {
        let lower = message.lowercased()
        if ["login", "log in", "authenticat", "401"].contains(where: lower.contains) { return .notSignedIn(ClaudeAgentProvider.cli) }
        if ["rate limit", "usage limit", "429"].contains(where: lower.contains) { return .rateLimited(retryAfter: nil) }
        return .cliFailed(cli: ClaudeAgentProvider.cli, code: nil)
    }
}
