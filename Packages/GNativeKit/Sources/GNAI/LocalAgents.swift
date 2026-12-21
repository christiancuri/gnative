import Foundation

/// A CLI found on the machine.
///
/// The e-mail and other account data the CLIs print are discarded: only the signed-in boolean is kept.
public struct LocalAgent: Equatable, Sendable {
    public var kind: AgentKind
    public var version: String
    public var signedIn: Bool
    public var path: URL
}

/// What the search concluded about a CLI.
public enum AgentState: Equatable, Sendable {
    /// Installed and signed in.
    case ready
    /// Installed but not signed in.
    case notSignedIn
    /// Not found in the folders searched.
    case notFound
    /// The hand-picked path does not work (gone, not a file, not executable).
    case manualPathInvalid
    /// Found but it did not run (permission, deadline, invalid format...); the text says why.
    case failedToRun(String)
}

/// The state of a CLI, with the reason and the path, for the Settings screen.
public struct AgentReport: Equatable, Sendable {
    public var kind: AgentKind
    public var state: AgentState
    /// The path used or tried (the manual one, if there was one).
    public var path: URL?
    public var version: String?

    /// One English line with the state, the reason and the path.
    public func describe() -> String {
        let name = kind.binaryName
        let at = path.map { " at \($0.path)" } ?? ""
        switch state {
        case .ready: return "\(name) \(version ?? "(unknown version)")\(at)"
        case .notSignedIn: return "\(name) is installed\(at) but not signed in. Run `\(name)` in Terminal to sign in."
        case .notFound:
            return "\(name) wasn’t found in PATH, your login shell’s PATH or the usual folders. Use Locate… to choose it."
        case .manualPathInvalid: return "The \(name) file you chose is missing or not executable\(at)."
        case let .failedToRun(reason): return "\(name)\(at) failed to run: \(reason)."
        }
    }

    public var isReady: Bool { state == .ready }

    fileprivate var localAgent: LocalAgent? {
        guard let version, let path else { return nil }
        switch state {
        case .ready: return LocalAgent(kind: kind, version: version, signedIn: true, path: path)
        case .notSignedIn: return LocalAgent(kind: kind, version: version, signedIn: false, path: path)
        default: return nil
        }
    }
}

public enum LocalAgents {
    private static let probeTimeout: Duration = .seconds(10)

    /// Finds `claude` and `codex` (manual path, `PATH`, login shell, usual folders).
    public static func detect(search: AgentSearch = .shared) async -> [LocalAgent] {
        await inspect(search: search).compactMap(\.localAgent)
    }

    /// Like `detect`, with the given folders and no manual path (tests with a fake binary).
    public static func detect(in dirs: [URL]) async -> [LocalAgent] {
        await inspect(in: dirs, manual: [nil, nil]).compactMap(\.localAgent)
    }

    /// The state of `claude` and `codex` (always two reports, in that order), with the reason for each failure.
    public static func inspect(search: AgentSearch = .shared) async -> [AgentReport] {
        let dirs = await search.defaultSearchDirs()
        return await inspect(in: dirs, manual: [await search.manualPath(.claude), await search.manualPath(.codex)])
    }

    /// Like `inspect`, with the given folders and manual paths `[claude, codex]`.
    public static func inspect(in dirs: [URL], manual: [URL?]) async -> [AgentReport] {
        let claudeManual = manual.first.flatMap { $0 }
        let codexManual = manual.count > 1 ? manual[1] : nil
        async let claude = inspect(.claude, dirs, claudeManual)
        async let codex = inspect(.codex, dirs, codexManual)
        return await [claude, codex]
    }

    private static func inspect(_ kind: AgentKind, _ dirs: [URL], _ manual: URL?) async -> AgentReport {
        var report = AgentReport(kind: kind, state: .notFound, path: manual, version: nil)
        let path: URL
        do {
            path = try AgentDiscovery.resolve(kind, dirs: dirs, manual: manual)
        } catch {
            if case .cliNotFound(_, .some) = error { report.state = .manualPathInvalid }
            return report
        }
        report.path = path
        let environment = ProcessSupport.environment(dirs: dirs, remove: [])
        let version: String?
        switch await ProcessSupport.capture(path, arguments: ["--version"], environment: environment, timeout: probeTimeout) {
        case let .failure(failure):
            report.state = .failedToRun(failure.reason)
            return report
        case let .success((_, output)):
            let words = output.split(whereSeparator: \.isWhitespace)
            version = (kind == .claude ? words.first : words.last).map(String.init)
        }
        guard let version else {
            report.state = .failedToRun("it printed no version")
            return report
        }
        report.version = version
        let signedIn = await isSignedIn(kind, path, environment)
        report.state = signedIn ? .ready : .notSignedIn
        return report
    }

    private static func isSignedIn(_ kind: AgentKind, _ path: URL, _ environment: [String: String]) async -> Bool {
        switch kind {
        case .claude:
            // `claude auth status` prints JSON (with e-mail and organization): only `loggedIn` matters.
            guard case let .success((_, output)) = await ProcessSupport.capture(
                path, arguments: ["auth", "status"], environment: environment, timeout: probeTimeout
            ) else { return false }
            return parseJSONObject(output.trimmingCharacters(in: .whitespacesAndNewlines))?.bool("loggedIn") == true
        case .codex:
            guard case let .success((succeeded, output)) = await ProcessSupport.capture(
                path, arguments: ["login", "status"], environment: environment, timeout: probeTimeout
            ), succeeded else { return false }
            let lower = output.lowercased()
            return lower.contains("logged in") && !lower.contains("not logged in")
        }
    }
}
