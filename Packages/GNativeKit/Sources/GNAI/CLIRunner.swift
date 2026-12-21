import Foundation
import os

/// Interprets one stdout line of a CLI.
protocol CLILineParser: Sendable {
    mutating func parse(_ line: String) throws(AIError) -> [AIChunk]
}

struct CLISpec: Sendable {
    var cli: String
    var program: URL
    var arguments: [String]
    /// The prompt goes through stdin: the e-mail content never shows in `ps`.
    var stdin: String
    /// Variables removed from the environment (API keys that would swap the subscription for billing).
    var environmentRemove: [String]
    /// Arguments that depend on the working directory (Codex's `-C <dir> -`).
    var trailingArguments: @Sendable (URL) -> [String]
    /// The folders for `PATH`.
    var searchDirs: @Sendable () async -> [URL]
    var idleTimeout: Duration
    var totalTimeout: Duration
}

/// Runs the user's CLIs (`claude`, `codex`) as a child process, without tools, with deadlines and cancellation.
enum CLIRunner {
    static let defaultIdleTimeout: Duration = .seconds(90)
    static let defaultTotalTimeout: Duration = .seconds(180)

    /// Runs the CLI in an empty temporary directory and turns its output into chunks. Dropping the stream kills the process.
    static func stream<Parser: CLILineParser>(_ spec: CLISpec, parser: Parser) -> AIStream {
        let (stream, continuation) = AIStream.makeStream()
        let pid = OSAllocatedUnfairLock<pid_t>(initialState: 0)
        let task = Task {
            do throws(AIError) {
                try await AIHTTP.withWatchdog(idle: spec.idleTimeout, total: spec.totalTimeout) { activity throws(AIError) in
                    try await run(spec, parser, activity, continuation, pid)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
            ProcessSupport.kill(pid.withLock { $0 })
        }
        return stream
    }

    private static func run<Parser: CLILineParser>(
        _ spec: CLISpec, _ parser: Parser, _ activity: AIHTTP.Activity, _ continuation: AIStream.Continuation,
        _ pidBox: OSAllocatedUnfairLock<pid_t>
    ) async throws(AIError) {
        var parser = parser
        let workdir = FileManager.default.temporaryDirectory.appendingPathComponent("gn-ai-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workdir, withIntermediateDirectories: true)
        } catch {
            throw .io(ProcessSupport.describe(error))
        }
        defer { try? FileManager.default.removeItem(at: workdir) }

        let process = Process()
        process.executableURL = spec.program
        process.arguments = spec.arguments + spec.trailingArguments(workdir)
        process.currentDirectoryURL = workdir
        process.environment = ProcessSupport.environment(dirs: await spec.searchDirs(), remove: spec.environmentRemove)
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let (exits, exitContinuation) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in
            exitContinuation.yield()
            exitContinuation.finish()
        }
        try await ProcessSupport.start(process, cli: spec.cli, program: spec.program)
        let pid = process.processIdentifier
        pidBox.withLock { $0 = pid }
        defer { ProcessSupport.kill(pid) }
        activity.touch()

        // Write the prompt off the reading path so a child that fills its output before reading everything cannot deadlock us.
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        let prompt = Data(spec.stdin.utf8)
        Task.detached {
            try? writer.write(contentsOf: prompt)
            try? writer.close()
        }

        let finished: Bool
        do {
            finished = try await withTaskCancellationHandler {
                for try await line in output.fileHandleForReading.bytes.lines {
                    activity.touch()
                    for chunk in try parser.parse(line) {
                        continuation.yield(chunk)
                        if chunk == .done { return true }
                    }
                }
                return false
            } onCancel: {
                ProcessSupport.kill(pid)
            }
        } catch {
            throw AIError.from(error)
        }
        if finished { return }
        // The output ended without the final event: the exit code says what happened.
        guard await ProcessSupport.waitForExit(exits, timeout: .seconds(5)) else { throw .timeout }
        if process.terminationStatus == 0 { throw .badResponse("the CLI ended without a final event") }
        let code: Int32? = process.terminationReason == .exit ? process.terminationStatus : nil
        throw .cliFailed(cli: spec.cli, code: code)
    }
}

/// The CLI gets one prompt: the messages become a transcript.
func cliTranscript(_ request: AIRequest) -> String {
    if request.messages.count == 1, let only = request.messages.first { return only.content }
    return request.messages.map { "[\($0.role.rawValue)]\n\($0.content)" }.joined(separator: "\n\n")
}
