import Foundation

/// Which CLI.
public enum AgentKind: Sendable, Hashable {
    case claude
    case codex

    /// The executable name.
    public var binaryName: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        }
    }
}

/// Finding the `claude` and `codex` CLIs.
///
/// An app opened from Finder inherits only `/usr/bin:/bin:/usr/sbin:/sbin`. So the search adds, in order: the path chosen by hand, the
/// process `PATH`, the user's login shell `PATH` (run once, with a deadline, and kept) and the usual folders. The child runs with
/// the same `PATH` (Node CLIs need `node`).
public enum AgentDiscovery {
    /// Deadline of the login shell (interactive shells with many plugins are slow).
    public static let loginShellTimeout: Duration = .seconds(3)
    private static let markStart = "__GN_PATH_START__"
    private static let markEnd = "__GN_PATH_END__"

    /// Joins the three sources without repeating folders.
    static func mergeDirs(process: [URL], login: [URL], home: URL?) -> [URL] {
        var seen: Set<String> = []
        var out: [URL] = []
        for dir in process + login + commonDirs(home: home) where !dir.path.isEmpty && seen.insert(dir.path).inserted {
            out.append(dir)
        }
        return out
    }

    /// The usual install folders (`~/.nvm/versions/node/*/bin` is expanded).
    static func commonDirs(home: URL?) -> [URL] {
        var dirs: [URL] = []
        if let home {
            dirs += [".local/bin", ".claude/local"].map { home.appendingPathComponent($0) }
        }
        dirs += ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
        if let home {
            dirs += [".npm-global/bin", ".bun/bin", ".volta/bin"].map { home.appendingPathComponent($0) }
            let nvmRoot = home.appendingPathComponent(".nvm/versions/node")
            let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvmRoot.path)) ?? []
            // Newest versions first (lexical order, good enough).
            dirs += versions.sorted(by: >).map { nvmRoot.appendingPathComponent($0).appendingPathComponent("bin") }
            dirs.append(home.appendingPathComponent(".cargo/bin"))
        }
        dirs += ["/usr/bin", "/bin"].map { URL(fileURLWithPath: $0) }
        return dirs
    }

    private static func isExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: url.path)
    }

    /// The first executable with that name in the given folders.
    public static func findProgram(_ name: String, in dirs: [URL]) -> URL? {
        dirs.map { $0.appendingPathComponent(name) }.first(where: isExecutable)
    }

    /// Checks a path chosen in the panel: it exists, is a file and is executable. Nil when fine, otherwise the reason (for the UI).
    public static func validateManualPath(_ url: URL) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return "\(url.path) can’t be read" }
        if isDirectory.boolValue { return "\(url.path) is not a file" }
        if !FileManager.default.isExecutableFile(atPath: url.path) { return "\(url.path) is not executable" }
        return nil
    }

    /// Resolves the executable: the manual path (if any) or a search in the given folders.
    ///
    /// - Throws: `AIError.cliNotFound`, with the manual path when it is the one that does not work.
    public static func resolve(_ kind: AgentKind, dirs: [URL], manual: URL?) throws(AIError) -> URL {
        let cli = kind.binaryName
        if let manual {
            if validateManualPath(manual) == nil { return manual }
            throw .cliNotFound(cli: cli, path: manual.path)
        }
        guard let found = findProgram(cli, in: dirs) else { throw .cliNotFound(cli: cli, path: nil) }
        return found
    }

    /// `$SHELL -lic 'printf ...$PATH'` with a deadline. Markers surround the value because interactive shells may print noise
    /// (plugin messages). Nil if it failed or ran out of time.
    static func loginShellPath(shell: URL, timeout: Duration) async -> [URL]? {
        let script = "printf '%s%s%s' '\(markStart)' \"$PATH\" '\(markEnd)'"
        let result = await ProcessSupport.capture(shell, arguments: ["-lic", script], environment: nil, timeout: timeout)
        guard case let .success((_, output)) = result,
              let start = output.range(of: markStart), let end = output.range(of: markEnd, range: start.upperBound..<output.endIndex)
        else { return nil }
        return output[start.upperBound..<end.lowerBound].split(separator: ":").map { URL(fileURLWithPath: String($0)) }
    }
}

/// The search state: the login shell `PATH` (run once) and the paths the user chose with "Locate…".
public actor AgentSearch {
    public static let shared = AgentSearch()

    private var loginDirs: [URL]?
    private var manual: [AgentKind: URL] = [:]
    private let shell: URL?
    private let environment: [String: String]

    public init(shell: URL? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.shell = shell
        self.environment = environment
    }

    /// Sets (or clears, with nil) the path the user chose in "Locate…". The app keeps it in preferences and calls this on launch and
    /// on every change.
    public func setManualPath(_ kind: AgentKind, _ path: URL?) { manual[kind] = path }

    /// The hand-picked path of that CLI, if any.
    public func manualPath(_ kind: AgentKind) -> URL? { manual[kind] }

    /// Forgets the stored login shell `PATH`: the next search runs the shell again ("Re-check").
    public func refreshSearchCache() { loginDirs = nil }

    /// Runs the login shell now, if it has not run. Call off the main thread, at app start.
    public func prewarm() async { _ = await defaultSearchDirs() }

    /// Where to look for the CLIs: process `PATH`, login shell `PATH` and the usual folders. The first call may wait up to 3 s for the
    /// login shell; after that it comes from the cache.
    public func defaultSearchDirs() async -> [URL] {
        let process = (environment["PATH"] ?? "").split(separator: ":").map { URL(fileURLWithPath: String($0)) }
        let home = environment["HOME"].map { URL(fileURLWithPath: $0) }
        if loginDirs == nil {
            let shellURL = shell ?? URL(fileURLWithPath: environment["SHELL"] ?? "/bin/zsh")
            loginDirs = await AgentDiscovery.loginShellPath(shell: shellURL, timeout: AgentDiscovery.loginShellTimeout) ?? []
        }
        return AgentDiscovery.mergeDirs(process: process, login: loginDirs ?? [], home: home)
    }

    /// Resolves a CLI's executable with the manual path and the default search.
    public func resolveAgent(_ kind: AgentKind) async throws(AIError) -> URL {
        let dirs = await defaultSearchDirs()
        return try AgentDiscovery.resolve(kind, dirs: dirs, manual: manual[kind])
    }
}
