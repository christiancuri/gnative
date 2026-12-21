import Foundation

/// Codex agent: the user's `codex` CLI in non-interactive `exec` (`--json`), read-only sandbox. Uses the user's account, no key.
public struct CodexAgentProvider: AIProvider {
    static let cli = "codex"

    private let program: URL
    private var model: String?
    private var fast = false
    private var defaultEffort: Effort?
    private var idleTimeout = CLIRunner.defaultIdleTimeout
    private var totalTimeout = CLIRunner.defaultTotalTimeout
    private var searchDirs: @Sendable () async -> [URL] = { await AgentSearch.shared.defaultSearchDirs() }

    public init(program: URL) { self.program = program }

    /// Looks for `codex` (manual path, `PATH`, login shell, usual folders); nil when it is not there.
    public static func locate(search: AgentSearch = .shared) async -> CodexAgentProvider? {
        (try? await search.resolveAgent(.codex)).map(CodexAgentProvider.init(program:))
    }

    /// Pins the model; without it Codex's own default applies.
    public func withModel(_ model: String) -> CodexAgentProvider {
        var copy = self
        copy.model = model
        return copy
    }

    /// Fast service tier (`-c service_tier="fast"`). `--ignore-user-config` drops the user's own tier, so it is passed here.
    public func withFast(_ fast: Bool) -> CodexAgentProvider {
        var copy = self
        copy.fast = fast
        return copy
    }

    /// The effort for requests that do not set one.
    public func withDefaultEffort(_ effort: Effort?) -> CodexAgentProvider {
        var copy = self
        copy.defaultEffort = effort
        return copy
    }

    public func withTimeouts(idle: Duration, total: Duration) -> CodexAgentProvider {
        var copy = self
        copy.idleTimeout = idle
        copy.totalTimeout = total
        return copy
    }

    /// The folders for the child's `PATH` (tests pass fixed ones to skip the login shell).
    public func withSearchDirs(_ dirs: [URL]) -> CodexAgentProvider {
        var copy = self
        copy.searchDirs = { dirs }
        return copy
    }

    public func stream(_ request: AIRequest) -> AIStream {
        // No tools: `exec` has no option that turns them all off, so the read-only sandbox, the empty temporary directory (`-C` and
        // cwd), the `never` approval, the user's config ignored (no MCP or plugins of theirs) and the shell, plugin and browser
        // features turned off are combined.
        var arguments = [
            "exec", "--json", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--sandbox", "read-only",
            "-c", "approval_policy=\"never\"", "-c", "web_search=\"disabled\"",
        ]
        for feature in [
            "shell_tool", "unified_exec", "apps", "plugins", "multi_agent", "browser_use", "computer_use", "image_generation",
        ] {
            arguments += ["--disable", feature]
        }
        if let model { arguments += ["--model", model] }
        // `codex exec -c model_reasoning_effort=...` (no own flag, and no fast mode in `--help`).
        if let effort = request.effort ?? defaultEffort { arguments += ["-c", "model_reasoning_effort=\"\(effort.rawValue)\""] }
        // `service_tier` is a config key; the CLI has no flag for it. Both `fast` on the request and the provider turn it on.
        if fast || request.fast { arguments += ["-c", "service_tier=\"fast\""] }
        // `exec` has no system prompt: the instructions go at the start of stdin (`-` = read from it).
        let stdin = "<instructions>\n\(request.system)\n</instructions>\n\n\(cliTranscript(request))"
        let spec = CLISpec(
            cli: Self.cli, program: program, arguments: arguments, stdin: stdin, environmentRemove: ["OPENAI_API_KEY", "CODEX_API_KEY"],
            trailingArguments: { ["-C", $0.path, "-"] }, searchDirs: searchDirs, idleTimeout: idleTimeout, totalTimeout: totalTimeout
        )
        return CLIRunner.stream(spec, parser: CodexLineParser(model: model))
    }

    public func test() async throws(AIError) -> String {
        try await AIProbe.run(stream(AIProbe.request()), fallback: model ?? "codex (default model)")
    }
}

struct CodexLineParser: CLILineParser {
    var model: String?

    mutating func parse(_ line: String) throws(AIError) -> [AIChunk] {
        guard let json = parseJSONObject(line.trimmingCharacters(in: .whitespacesAndNewlines)) else { return [] }
        var out: [AIChunk] = []
        if let pinned = model {
            out.append(.model(pinned))
            model = nil
        }
        switch json.string("type") {
        // Codex does not stream the text: the message arrives whole.
        case "item.completed":
            let item = json.object("item")
            if item?.string("type") == "agent_message", let text = item?.string("text"), !text.isEmpty { out.append(.text(text)) }
        case "turn.completed":
            out.append(.done)
        case "turn.failed", "error":
            let message = (json.object("error")?.string("message") ?? json.string("message") ?? "").lowercased()
            if ["login", "log in", "auth", "401"].contains(where: message.contains) { throw .notSignedIn(CodexAgentProvider.cli) }
            if ["rate limit", "usage limit"].contains(where: message.contains) { throw .rateLimited(retryAfter: nil) }
            throw .cliFailed(cli: CodexAgentProvider.cli, code: nil)
        default:
            break
        }
        return out
    }
}
