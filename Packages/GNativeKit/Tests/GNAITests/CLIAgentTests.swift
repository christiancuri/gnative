import Foundation
@testable import GNAI
import Testing

private let claudeOK = """
printf '%s\\n' "$@" > "$OUT/args"
cat > "$OUT/stdin"
pwd > "$OUT/cwd"
ls -A | wc -l > "$OUT/cwd_entries"
env | grep -c '^ANTHROPIC_API_KEY=' > "$OUT/key_env"
echo 'not json, ignored'
echo '{"type":"system","subtype":"init","model":"claude-sonnet-5-5"}'
echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hel"}}}'
echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"lo"}}}'
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Hello"}]}}'
echo '{"type":"result","subtype":"success","is_error":false,"result":"Hello"}'
"""

@Suite("GNAI Claude agent", .serialized)
struct ClaudeAgentTests {
    private func provider(_ program: URL) -> ClaudeAgentProvider {
        ClaudeAgentProvider(program: program).withSearchDirs([])
    }

    @Test func runsWithoutToolsAndStreams() async throws {
        let dir = TempDirectory()
        let out = dir.path("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let program = try dir.script("claude", "OUT=\(out.path)\n\(claudeOK)")
        let got = try await collect(provider(program).stream(cliRequest()))
        #expect(got == [.model("claude-sonnet-5-5"), .text("Hel"), .text("lo"), .done])
        let args = try String(contentsOf: out.appendingPathComponent("args"), encoding: .utf8).components(separatedBy: "\n")
        for flag in ["-p", "--safe-mode", "--strict-mcp-config", "--no-session-persistence", "--disable-slash-commands"] {
            #expect(args.contains(flag), Comment(rawValue: "missing \(flag): \(args)"))
        }
        func value(after flag: String) -> String? { args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        #expect(value(after: "--output-format") == "stream-json")
        #expect(value(after: "--tools") == "", "all tools must be disabled")
        #expect(value(after: "--model") == "claude-sonnet-5-5")
        #expect(value(after: "--system-prompt") == "SYS PROMPT")
        // The e-mail content goes through stdin, never argv.
        #expect(!args.contains { $0.contains("PRIVATE") })
        #expect(dir.read("out/stdin") == "PRIVATE BODY")
        #expect(dir.read("out/cwd_entries").trimmingCharacters(in: .whitespacesAndNewlines) == "0", "cwd must be empty")
        #expect(dir.read("out/key_env").trimmingCharacters(in: .whitespacesAndNewlines) == "0")
    }

    @Test func fallsBackToTheAssistantEventWithoutPartials() async throws {
        let dir = TempDirectory()
        let program = try dir.script("claude", """
        cat > /dev/null
        echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Whole"}]}}'
        echo '{"type":"result","is_error":false,"result":"Whole"}'
        """)
        #expect(try await collectText(provider(program).stream(cliRequest())) == "Whole")
    }

    @Test func notSignedInAndExitFailure() async throws {
        let dir = TempDirectory()
        let unauthenticated = try dir.script("claude-unauth", """
        cat > /dev/null
        echo '{"type":"result","is_error":true,"result":"Not logged in · Please run /login"}'
        """)
        await #expect(throws: AIError.notSignedIn("claude")) { try await collectText(provider(unauthenticated).stream(cliRequest())) }

        let crash = try dir.script("claude-crash", "cat > /dev/null\nexit 3")
        await #expect(throws: AIError.cliFailed(cli: "claude", code: 3)) { try await collectText(provider(crash).stream(cliRequest())) }

        let missing = dir.path("missing")
        await #expect(throws: AIError.cliNotFound(cli: "claude", path: missing.path)) {
            try await collectText(provider(missing).stream(cliRequest()))
        }
    }

    @Test func timeoutKillsTheChild() async throws {
        let dir = TempDirectory()
        let pidFile = dir.path("pid")
        // Sleeps far longer than the deadline: only the provider's kill ends it.
        let program = try dir.script("claude", "echo $$ > \(pidFile.path)\nexec sleep 600")
        let slow = provider(program).withTimeouts(idle: .seconds(3), total: .seconds(60))
        await #expect(throws: AIError.timeout) { try await collectText(slow.stream(cliRequest())) }
        #expect(await assertProcessGone(pidFile: pidFile))
    }

    @Test func droppingTheStreamKillsTheChild() async throws {
        let dir = TempDirectory()
        let pidFile = dir.path("pid")
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"a"}}}"#
        let program = try dir.script("claude", "echo $$ > \(pidFile.path)\necho '\(line)'\nexec sleep 30")
        let agent = provider(program)
        let first = Task { () -> AIChunk? in
            for try await chunk in agent.stream(cliRequest()) { return chunk }
            return nil
        }
        #expect(try await first.value == .text("a"))
        #expect(await assertProcessGone(pidFile: pidFile))
    }

    @Test func spawnFailureNamesThePath() async throws {
        let dir = TempDirectory()
        let program = dir.path("claude")
        try Data("#!/nonexistent/interp\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let error = await #expect(throws: AIError.self) { try await collectText(provider(program).stream(cliRequest())) }
        guard case let .cliSpawnFailed(cli, path, _) = error else {
            Issue.record("expected cliSpawnFailed, got \(String(describing: error))")
            return
        }
        #expect(cli == "claude" && path == program.path)
        #expect(error?.description.contains(program.path) == true)
    }

    @Test func testConnectionReportsTheModel() async throws {
        let dir = TempDirectory()
        let program = try dir.script("claude", claudeOK.replacingOccurrences(of: "$OUT", with: "/dev/null/x"))
        // The redirects to /dev/null/x fail without stopping the script; what matters is the JSON output.
        #expect(try await provider(program).test() == "claude-sonnet-5-5")
    }

    @Test func passesEffortOnlyWhenSupported() async throws {
        let dir = TempDirectory()
        let program = try dir.script("claude", """
        printf '%s\\n' "$@" > "\(dir.url.path)/args"
        cat > /dev/null
        echo '{"type":"result","is_error":false,"result":"ok"}'
        """)
        func args() -> [String] { dir.read("args").components(separatedBy: "\n") }
        let opus = provider(program).withModel("claude-opus-5-5")
        _ = try await collectText(opus.stream(cliRequest(effort: .max)))
        let sent = args()
        let at = try #require(sent.firstIndex(of: "--effort"))
        #expect(sent[at + 1] == "max")
        // Fast mode has no flag in the CLI: it never goes.
        _ = try await collectText(opus.stream(cliRequest(fast: true)))
        #expect(!args().contains { $0 == "--effort" || $0.contains("fast") })
        // Haiku 4.5 takes no effort.
        _ = try await collectText(provider(program).withModel("claude-haiku-4-5").stream(cliRequest(effort: .high)))
        #expect(!args().contains("--effort"))
    }
}

@Suite("GNAI Codex agent", .serialized)
struct CodexAgentTests {
    private func provider(_ program: URL) -> CodexAgentProvider {
        CodexAgentProvider(program: program).withSearchDirs([])
    }

    @Test func runsReadOnlyInAnEmptyDirectory() async throws {
        let dir = TempDirectory()
        let out = dir.path("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let program = try dir.script("codex", """
        OUT=\(out.path)
        printf '%s\\n' "$@" > "$OUT/args"
        cat > "$OUT/stdin"
        ls -A | wc -l > "$OUT/cwd_entries"
        echo '{"type":"thread.started","thread_id":"t"}'
        echo '{"type":"item.completed","item":{"id":"i0","type":"reasoning","text":"thinking"}}'
        printf '%s\\n' '{"type":"item.completed","item":{"id":"i1","type":"agent_message","text":"SUBJECT: Hi\\n\\nBody"}}'
        echo '{"type":"turn.completed","usage":{}}'
        """)
        let agent = provider(program).withModel("gpt-5-codex")
        let got = try await collect(agent.stream(cliRequest()))
        #expect(got == [.model("gpt-5-codex"), .text("SUBJECT: Hi\n\nBody"), .done])
        let args = dir.read("out/args").components(separatedBy: "\n").dropLast()
        #expect(args.first == "exec")
        for flag in ["--json", "--ephemeral", "--ignore-user-config"] {
            #expect(args.contains(flag), Comment(rawValue: flag))
        }
        func value(after flag: String) -> String? { args.firstIndex(of: flag).map { args[$0 + 1] } }
        #expect(value(after: "--sandbox") == "read-only")
        #expect(value(after: "--model") == "gpt-5-codex")
        #expect(args.last == "-")
        #expect(zip(args, args.dropFirst()).contains { $0 == "--disable" && $1 == "shell_tool" })
        #expect(!args.contains { $0.contains("PRIVATE") })
        let stdin = dir.read("out/stdin")
        #expect(stdin.contains("SYS PROMPT") && stdin.contains("PRIVATE BODY"))
        #expect(dir.read("out/cwd_entries").trimmingCharacters(in: .whitespacesAndNewlines) == "0")
    }

    @Test func failures() async throws {
        let dir = TempDirectory()
        let unauthenticated = try dir.script("codex-unauth", """
        cat > /dev/null
        echo '{"type":"error","message":"401 Unauthorized: please log in"}'
        """)
        await #expect(throws: AIError.notSignedIn("codex")) { try await collectText(provider(unauthenticated).stream(cliRequest())) }
        let failed = try dir.script("codex-failed", """
        cat > /dev/null
        echo '{"type":"turn.failed","error":{"message":"boom"}}'
        """)
        await #expect(throws: AIError.cliFailed(cli: "codex", code: nil)) { try await collectText(provider(failed).stream(cliRequest())) }
    }

    @Test func passesEffortAsConfig() async throws {
        let dir = TempDirectory()
        let program = try dir.script("codex", """
        printf '%s\\n' "$@" > "\(dir.url.path)/args"
        cat > /dev/null
        echo '{"type":"turn.completed"}'
        """)
        let agent = provider(program)
        _ = try await collectText(agent.stream(cliRequest(effort: .high)))
        #expect(dir.read("args").components(separatedBy: "\n").contains("model_reasoning_effort=\"high\""))
        _ = try await collectText(agent.stream(cliRequest()))
        #expect(!dir.read("args").contains("reasoning_effort"))
    }
}

@Suite("GNAI agent speed and effort", .serialized)
struct AgentOptionsTests {
    private func args(_ build: (URL) -> any AIProvider, request: AIRequest = cliRequest()) async throws -> [String] {
        let dir = TempDirectory()
        let program = try dir.script("agent", """
        printf '%s\\n' "$@" > "\(dir.url.path)/args"
        cat > /dev/null
        echo '{"type":"turn.completed"}'
        echo '{"type":"result","result":"ok","is_error":false}'
        """)
        _ = try? await collectText(build(program).stream(request))
        return dir.read("args").components(separatedBy: "\n")
    }

    @Test func codexFastAddsTheServiceTier() async throws {
        let fast = try await args({ CodexAgentProvider(program: $0).withSearchDirs([]).withFast(true) })
        #expect(zip(fast, fast.dropFirst()).contains { $0 == "-c" && $1 == "service_tier=\"fast\"" })
        let standard = try await args({ CodexAgentProvider(program: $0).withSearchDirs([]).withFast(false) })
        #expect(!standard.contains { $0.contains("service_tier") })
        let perRequest = try await args({ CodexAgentProvider(program: $0).withSearchDirs([]) }, request: cliRequest(fast: true))
        #expect(perRequest.contains("service_tier=\"fast\""))
    }

    @Test func codexDefaultEffortAppliesUnlessTheRequestSetsOne() async throws {
        let defaulted = try await args({ CodexAgentProvider(program: $0).withSearchDirs([]).withDefaultEffort(.xhigh) })
        #expect(defaulted.contains("model_reasoning_effort=\"xhigh\""))
        let override = try await args({ CodexAgentProvider(program: $0).withSearchDirs([]).withDefaultEffort(.xhigh) }, request: cliRequest(effort: .low))
        #expect(override.contains("model_reasoning_effort=\"low\"") && !override.contains("model_reasoning_effort=\"xhigh\""))
    }

    @Test func claudeDefaultEffortIsPassedAsTheFlag() async throws {
        let list = try await args({ ClaudeAgentProvider(program: $0).withSearchDirs([]).withDefaultEffort(.high) })
        #expect(zip(list, list.dropFirst()).contains { $0 == "--effort" && $1 == "high" })
        let none = try await args({ ClaudeAgentProvider(program: $0).withSearchDirs([]) })
        #expect(!none.contains("--effort"))
    }
}

@Suite("GNAI local agent detection", .serialized)
struct LocalAgentTests {
    private static let claudeSignedIn = """
    case "$1" in
      --version) echo "2.1.300 (Claude Code)";;
      auth) echo '{"loggedIn": true, "email": "someone@example.com"}';;
    esac
    """

    @Test func readsVersionAndLoginState() async throws {
        let dir = TempDirectory()
        try dir.script("claude", Self.claudeSignedIn)
        try dir.script("codex", """
        case "$1" in
          --version) echo "codex-cli 0.156.1";;
          login) echo "Not logged in" >&2; exit 1;;
        esac
        """)
        let agents = await LocalAgents.detect(in: [dir.url])
        #expect(agents.count == 2)
        guard agents.count == 2 else { return }
        #expect(agents[0].kind == .claude && agents[0].version == "2.1.300" && agents[0].signedIn)
        #expect(agents[1].kind == .codex && agents[1].version == "0.156.1" && !agents[1].signedIn)
        #expect(!"\(agents)".contains("someone@example.com"))
        let empty = TempDirectory()
        #expect(await LocalAgents.detect(in: [empty.url]).isEmpty)
    }

    @Test func inspectionExplainsEachFailureWithThePath() async throws {
        let dir = TempDirectory()
        // Not signed in.
        let claudePath = try dir.script("claude", """
        case "$1" in
          --version) echo "2.1.300 (Claude Code)";;
          auth) echo '{"loggedIn": false}';;
        esac
        """)
        // Does not run: the shebang's interpreter does not exist.
        let broken = TempDirectory()
        let codexPath = broken.path("codex")
        try Data("#!/nonexistent/interp\n".utf8).write(to: codexPath)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codexPath.path)

        let reports = await LocalAgents.inspect(in: [dir.url, broken.url], manual: [nil, nil])
        #expect(reports[0].state == .notSignedIn)
        #expect(reports[0].path == claudePath)
        #expect(reports[0].describe().contains(claudePath.path))
        guard case .failedToRun = reports[1].state else {
            Issue.record("expected failedToRun, got \(reports[1].state)")
            return
        }
        #expect(reports[1].describe().contains(codexPath.path))

        // Nothing in the folders: "not found"; a bad manual path: the path shows up.
        let empty = TempDirectory()
        let gone = empty.path("moved/claude")
        let missing = await LocalAgents.inspect(in: [empty.url], manual: [gone, nil])
        #expect(missing[0].state == .manualPathInvalid)
        #expect(missing[0].describe().contains(gone.path))
        #expect(missing[1].state == .notFound)
        #expect(missing[1].path == nil)
    }

    @Test func aManualPathBeatsTheSearchFolders() async throws {
        let search = TempDirectory()
        let manual = TempDirectory()
        try search.script("claude", "exit 1")
        let chosen = try manual.script("claude", """
        case "$1" in
          --version) echo "9.9.9 (Claude Code)";;
          auth) echo '{"loggedIn": true}';;
        esac
        """)
        let reports = await LocalAgents.inspect(in: [search.url], manual: [chosen, nil])
        #expect(reports[0].state == .ready)
        #expect(reports[0].path == chosen)
    }
}
