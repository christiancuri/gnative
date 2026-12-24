import Foundation
import GNCore

/// The folder a search starts from.
public enum SearchMailbox: Hashable, Sendable {
    /// Only the Inbox, unless the query has an `in:` operator.
    case inbox
    /// Everything except Spam and Trash, unless the query has an `in:` operator.
    case allMail
}

public enum AccountSelection: Hashable, Sendable {
    case account(AccountID)
    /// Unified search: every account the store knows.
    case all
    /// Unified search over a set of accounts (a saved view): results only come from the ones the store knows.
    case accounts(Set<AccountID>)
}

public struct SearchScope: Hashable, Sendable {
    public var mailbox: SearchMailbox
    public var accounts: AccountSelection

    public init(mailbox: SearchMailbox = .allMail, accounts: AccountSelection = .all) {
        self.mailbox = mailbox
        self.accounts = accounts
    }
}

public struct SearchResult: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// Found by the local index.
        case local
        /// Found by the server only (already cached, or fetched and stored now).
        case remote
    }

    public var thread: MailThread
    public var source: Source

    public init(thread: MailThread, source: Source) {
        self.thread = thread
        self.source = source
    }
}

/// An operator the UI can add to the query ("Narrow it down").
public struct NarrowSuggestion: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case sender
        case attachment
        case label
        case unread
    }

    public var kind: Kind
    /// The operator text to append, e.g. `from:ana@example.test`.
    public var operatorText: String
    /// What to show: the sender, the label name, or a fixed phrase for the attribute ones.
    public var title: String
    /// How many results it would keep.
    public var matchCount: Int

    /// The query text with the operator added.
    public func applied(to query: String) -> String {
        let base = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? operatorText : base + " " + operatorText
    }
}

public struct SearchOutcome: Sendable {
    /// What was sent to the server (`q`), scope included. Empty when nothing was searched.
    public var remoteQuery: String
    /// Local results first, then the server's, newest first, one per (account, thread).
    public var results: [SearchResult]
    /// Positive terms to highlight in subjects.
    public var highlightTerms: [String]
    public var suggestions: [NarrowSuggestion]
    /// False when the local answer ignored or approximated part of the query.
    public var isLocalExact: Bool
    /// Accounts whose server search failed (offline, quota...): the local answer still stands.
    public var remoteFailures: [AccountID: String]

    public static let empty = SearchOutcome(
        remoteQuery: "", results: [], highlightTerms: [], suggestions: [], isLocalExact: true, remoteFailures: [:]
    )
}

/// Case- and accent-insensitive highlighting of `terms` inside `text`.
public enum SearchHighlighter {
    public static func ranges(of terms: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for term in terms where !term.isEmpty {
            var cursor = text.startIndex
            while cursor < text.endIndex,
                  let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: cursor..<text.endIndex) {
                found.append(range)
                cursor = range.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        // Merge overlaps.
        var merged: [Range<String.Index>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}
