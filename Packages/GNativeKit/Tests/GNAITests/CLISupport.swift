import Foundation
@testable import GNAI

/// A temporary directory removed when the value goes away.
final class TempDirectory {
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("gn-ai-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func path(_ name: String) -> URL { url.appendingPathComponent(name) }

    /// Writes an executable `/bin/sh` script.
    @discardableResult
    func script(_ name: String, _ body: String) throws -> URL {
        let file = path(name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    func read(_ name: String) -> String { (try? String(contentsOf: path(name), encoding: .utf8)) ?? "" }
}

func collect(_ stream: AIStream) async throws -> [AIChunk] {
    var out: [AIChunk] = []
    for try await chunk in stream { out.append(chunk) }
    return out
}

func cliRequest(effort: Effort? = nil, fast: Bool = false) -> AIRequest {
    AIRequest(
        task: .draft, system: "SYS PROMPT", messages: [.user("PRIVATE BODY")], maxTokens: 100, effort: effort, fast: fast
    )
}

/// Waits for the fake binary to write its pid and then for that process to be gone.
func assertProcessGone(pidFile: URL) async -> Bool {
    guard await eventually(seconds: 10, { (try? String(contentsOf: pidFile, encoding: .utf8))?.isEmpty == false }),
          let text = try? String(contentsOf: pidFile, encoding: .utf8), let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { return false }
    return await eventually(seconds: 8) { kill(pid, 0) != 0 }
}
