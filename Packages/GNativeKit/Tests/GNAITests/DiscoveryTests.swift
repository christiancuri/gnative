import Foundation
@testable import GNAI
import Testing

@Suite("GNAI CLI discovery", .serialized)
struct DiscoveryTests {
    @Test func loginShellPathIgnoresNoiseAndSplits() async throws {
        let dir = TempDirectory()
        let shell = try dir.script("fakeshell", "echo noise; printf '__GN_PATH_START__/a/bin:/b/bin__GN_PATH_END__'; echo trailing")
        let dirs = await AgentDiscovery.loginShellPath(shell: shell, timeout: .seconds(3))
        #expect(dirs == [URL(fileURLWithPath: "/a/bin"), URL(fileURLWithPath: "/b/bin")])
    }

    @Test func loginShellPathTimesOut() async throws {
        let dir = TempDirectory()
        let shell = try dir.script("slowshell", "exec sleep 30")
        let start = ContinuousClock.now
        #expect(await AgentDiscovery.loginShellPath(shell: shell, timeout: .milliseconds(200)) == nil)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func missingShellIsNil() async {
        #expect(await AgentDiscovery.loginShellPath(shell: URL(fileURLWithPath: "/nonexistent/sh"), timeout: .seconds(1)) == nil)
    }

    @Test func commonDirsExpandNVMAndCoverTheList() throws {
        let home = TempDirectory()
        for version in ["v20.1.0", "v22.0.0"] {
            try FileManager.default.createDirectory(
                at: home.path(".nvm/versions/node/\(version)/bin"), withIntermediateDirectories: true
            )
        }
        let dirs = AgentDiscovery.commonDirs(home: home.url).map(\.path)
        let wanted = [
            ".local/bin", ".claude/local", ".npm-global/bin", ".bun/bin", ".volta/bin", ".cargo/bin",
            ".nvm/versions/node/v22.0.0/bin", ".nvm/versions/node/v20.1.0/bin",
        ]
        for relative in wanted {
            #expect(dirs.contains(home.path(relative).path), Comment(rawValue: relative))
        }
        #expect(dirs.contains("/opt/homebrew/bin") && dirs.contains("/usr/local/bin"))
        // Newest Node first.
        #expect(try #require(dirs.firstIndex(of: home.path(".nvm/versions/node/v22.0.0/bin").path))
            < #require(dirs.firstIndex(of: home.path(".nvm/versions/node/v20.1.0/bin").path)))
    }

    @Test func mergeDedupesAndKeepsTheProcessFirst() {
        let out = AgentDiscovery.mergeDirs(
            process: ["/x", "/usr/bin"].map { URL(fileURLWithPath: $0) }, login: ["/x", "/y"].map { URL(fileURLWithPath: $0) }, home: nil
        )
        #expect(out.prefix(3).map(\.path) == ["/x", "/usr/bin", "/y"])
        #expect(out.filter { $0.path == "/x" }.count == 1)
    }

    @Test func resolvePrefersManualAndExplainsABadManualPath() throws {
        let dir = TempDirectory()
        let good = try dir.script("claude", "true")
        let other = TempDirectory()
        try other.script("claude", "true")
        let dirs = [other.url]
        #expect(try AgentDiscovery.resolve(.claude, dirs: dirs, manual: good) == good)
        let missing = dir.path("gone")
        let error = #expect(throws: AIError.self) { try AgentDiscovery.resolve(.claude, dirs: dirs, manual: missing) }
        #expect(error == .cliNotFound(cli: "claude", path: missing.path))
        #expect(error?.description.contains("gone") == true)
        #expect(throws: AIError.cliNotFound(cli: "codex", path: nil)) { try AgentDiscovery.resolve(.codex, dirs: dirs, manual: nil) }
    }

    @Test func manualPathRoundtripOnAnIsolatedSearch() async {
        let search = AgentSearch(shell: URL(fileURLWithPath: "/nonexistent/sh"), environment: ["PATH": "/usr/bin"])
        let path = URL(fileURLWithPath: "/tmp/zz-codex")
        await search.setManualPath(.codex, path)
        #expect(await search.manualPath(.codex) == path)
        await search.setManualPath(.codex, nil)
        #expect(await search.manualPath(.codex) == nil)
        // The login shell is missing: the search still returns the process PATH and the usual folders, and does not run it again.
        let dirs = await search.defaultSearchDirs()
        #expect(dirs.first?.path == "/usr/bin" && dirs.map(\.path).contains("/opt/homebrew/bin"))
    }

    @Test func validateManualPathReasons() throws {
        let dir = TempDirectory()
        #expect(AgentDiscovery.validateManualPath(dir.path("nope"))?.contains("nope") == true)
        #expect(AgentDiscovery.validateManualPath(dir.url)?.contains("not a file") == true)
        let plain = dir.path("plain")
        try Data("x".utf8).write(to: plain)
        #expect(AgentDiscovery.validateManualPath(plain)?.contains("not executable") == true)
        #expect(try AgentDiscovery.validateManualPath(dir.script("ok", "true")) == nil)
    }
}
