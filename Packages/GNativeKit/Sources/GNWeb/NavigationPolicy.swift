import Foundation

/// What caused a navigation (mirrors `WKNavigationType`, so the policy stays testable without WebKit).
public enum NavigationKind: Sendable, Equatable {
    case linkActivated
    case formSubmitted
    case backForward
    case reload
    case formResubmitted
    /// Initial loads and everything the user did not do (redirects, `<meta refresh>`, scripts).
    case other
}

public enum NavigationDecision: Sendable, Equatable {
    /// Let WebKit load it (only our own scheme and `about:blank`).
    case allow
    case cancel
    /// Cancel and open in the default app.
    case openExternally(String)
    /// Cancel and hand the `mailto:` to the app (opens the composer).
    case mailto(String)
}

/// Nothing really navigates inside the message view: links go to the browser, `mailto:` to the composer, the
/// rest is cancelled.
public enum NavigationPolicy {
    /// Lower-case scheme of a URL, `nil` when there is none or it is malformed.
    public static func scheme(of url: String) -> String? {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard let colon = trimmed.firstIndex(of: ":") else { return nil }
        let scheme = trimmed[..<colon]
        guard let first = scheme.first, first.isASCII, first.isLetter,
              scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == ".") }) else { return nil }
        return scheme.lowercased()
    }

    public static func decide(_ url: String, kind: NavigationKind) -> NavigationDecision {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        switch (scheme(of: url), kind) {
        case (GNScheme.name?, .other):
            // Only documents; an attachment or asset never becomes a page, and a link cannot send the user elsewhere.
            switch GNScheme.parse(trimmed) {
            case .thread?, .message?: return .allow
            default: return .cancel
            }
        case ("about"?, .other) where trimmed.lowercased() == "about:blank":
            return .allow
        case ("http"?, .linkActivated), ("https"?, .linkActivated), ("tel"?, .linkActivated):
            return .openExternally(trimmed)
        case ("mailto"?, .linkActivated):
            return .mailto(trimmed)
        default:
            return .cancel
        }
    }
}
