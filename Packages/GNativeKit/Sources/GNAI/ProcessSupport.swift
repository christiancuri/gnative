import Foundation

/// Running child processes: output capture with a deadline, and the helpers the CLI runner shares.
enum ProcessSupport {
    /// Why a capture did not produce an output.
    struct CaptureFailure: Error, Equatable {
        var reason: String
    }

    /// Kills the child for good (SIGKILL); a pid that is gone is ignored.
    static func kill(_ pid: pid_t) {
        if pid > 0 { _ = Darwin.kill(pid, SIGKILL) }
    }

    /// An environment for the child: the inherited one without `remove`, with `PATH` widened to `dirs` (Node-based CLIs must find
    /// `node`).
    static func environment(dirs: [URL], remove: [String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for name in remove { environment[name] = nil }
        let home = environment["HOME"].map { URL(fileURLWithPath: $0) }
        let merged = AgentDiscovery.mergeDirs(process: dirs, login: [], home: home)
        environment["PATH"] = merged.map(\.path).joined(separator: ":")
        return environment
    }

    /// Why a script cannot start, found before trying: a `#!` line whose interpreter does not exist. (Foundation's `Process.run` can raise an
    /// Objective-C exception for that case instead of throwing, which no Swift code can catch.)
    static func preflight(_ program: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: program) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 256), head.starts(with: Array("#!".utf8)) else { return nil }
        let line = String(bytes: head, encoding: .utf8)?.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let interpreter = line.dropFirst(2).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        guard !interpreter.isEmpty, !FileManager.default.fileExists(atPath: interpreter) else { return nil }
        return "bad interpreter: \(interpreter): no such file"
    }

    /// Starts `process`; retries when the executable was just written (`ETXTBSY`). Maps the failure to the CLI errors.
    static func start(_ process: Process, cli: String, program: URL) async throws(AIError) {
        if FileManager.default.fileExists(atPath: program.path), let reason = preflight(program) {
            throw .cliSpawnFailed(cli: cli, path: program.path, reason: reason)
        }
        var attempts = 0
        while true {
            do {
                try process.run()
                return
            } catch {
                if !FileManager.default.fileExists(atPath: program.path) {
                    throw .cliNotFound(cli: cli, path: program.path)
                }
                attempts += 1
                if attempts >= 5 {
                    throw .cliSpawnFailed(cli: cli, path: program.path, reason: describe(error))
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    static func describe(_ error: any Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain { return String(cString: strerror(Int32(nsError.code))) }
        return nsError.localizedDescription
    }

    /// Waits for the process to end. `exits` yields once from the termination handler.
    static func waitForExit(_ exits: AsyncStream<Void>, timeout: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in exits { return true }
                return true
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            defer { group.cancelAll() }
            return await group.next() ?? false
        }
    }

    /// Runs the program and returns (exit succeeded, stdout and stderr together), or the reason it did not run or did not answer
    /// in time. stdin is empty.
    static func capture(
        _ program: URL, arguments: [String], environment: [String: String]?, timeout: Duration
    ) async -> Result<(succeeded: Bool, output: String), CaptureFailure> {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        let (exits, exitContinuation) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in
            exitContinuation.yield()
            exitContinuation.finish()
        }
        if let reason = preflight(program) { return .failure(CaptureFailure(reason: reason)) }
        do {
            try process.run()
        } catch {
            return .failure(CaptureFailure(reason: describe(error)))
        }
        let pid = process.processIdentifier
        let handle = pipe.fileHandleForReading
        let reader = Task.detached { handle.readDataToEndOfFile() }
        guard await waitForExit(exits, timeout: timeout) else {
            kill(pid)
            reader.cancel()
            let seconds = timeout.components.seconds
            return .failure(CaptureFailure(reason: "it didn’t answer within \(seconds) s"))
        }
        let data = await reader.value
        let text = String(bytes: data, encoding: .utf8) ?? String(data.map { Character(UnicodeScalar($0)) })
        return .success((process.terminationStatus == 0, text))
    }
}
