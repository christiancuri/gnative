import Foundation

/// `~/.config/gnative/test-accounts.toml`: the only accounts the dev tools may log into. Only the `accounts = [...]` key counts
/// (on one line or several); everything else is ignored.
public struct TestAccountAllowlist: Sendable, Equatable {
    public static var defaultFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/gnative/test-accounts.toml")
    }

    public private(set) var accounts: Set<String>

    public init(accounts: some Sequence<String>) {
        self.accounts = Set(accounts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
    }

    public init(parsing text: String) {
        var collected: [String] = []
        var inList = false
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            var rest = Substring(line)
            if !inList {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("accounts"), let equals = trimmed.firstIndex(of: "=") else { continue }
                rest = trimmed[trimmed.index(after: equals)...]
                inList = true
            }
            let closes = rest.contains("]")
            collected += Self.quoted(in: rest)
            if closes { inList = false }
        }
        self.init(accounts: collected)
    }

    public static func load(from url: URL = defaultFileURL) -> TestAccountAllowlist? {
        (try? String(contentsOf: url, encoding: .utf8)).map(TestAccountAllowlist.init(parsing:))
    }

    public func allows(_ email: String) -> Bool {
        accounts.contains(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private static func quoted(in text: Substring) -> [String] {
        var results: [String] = []
        var current: String?
        for character in text {
            if character == "\"" {
                if let value = current {
                    results.append(value)
                    current = nil
                } else {
                    current = ""
                }
            } else if current != nil {
                current?.append(character)
            }
        }
        return results
    }
}
