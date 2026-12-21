import Foundation

/// Inline images (`cid:`): the HTML points to `cid:<Content-ID>`; each reference becomes a URL of our scheme, which
/// the scheme handler serves from the inline parts of the message itself.
///
/// It rewrites only where a URL can be: `src`, `background`, `poster`, `srcset`, `url(…)` in `style` attributes and
/// in `<style>` blocks. A "cid:123" in running text is left alone.
public enum CidRewriter {
    /// `toURL` receives the Content-ID (without `cid:`, decoded) and returns the new URL, or `nil` when the
    /// message has no such part (the reference stays and WebKit just does not load it).
    public static func rewrite(_ html: String, toURL: (String) -> String?) -> String {
        guard html.range(of: "cid:", options: .caseInsensitive) != nil else { return html }
        var result = HTMLAttributes.replace(Patterns.startTag, in: html) { tag in
            rewriteTag(tag, toURL: toURL)
        }
        result = HTMLAttributes.replace(Patterns.styleBlock, in: result) { block in
            HTMLAttributes.replace(Patterns.cssURL, in: block) { rewriteCSSURL($0, toURL: toURL) }
        }
        return result
    }

    /// Content-IDs referenced by the HTML (decoded), in order, without repeats.
    public static func referencedContentIDs(in html: String) -> [String] {
        var found: [String] = []
        _ = rewrite(html) { id in
            if !found.contains(id) { found.append(id) }
            return nil
        }
        return found
    }

    private enum Patterns {
        static let startTag = make("<[a-zA-Z][^>]*>")
        static let styleBlock = make("<style[^>]*>.*?</style>", options: [.caseInsensitive, .dotMatchesLineSeparators])
        static let cssURL = make(#"url\(\s*(?:"([^"]*)"|'([^']*)'|([^)\s]*))\s*\)"#, options: [.caseInsensitive])
        static let attribute = make(#"(?<![\w-])(src|background|poster|srcset|style)\s*=\s*(?:"([^"]*)"|'([^']*)')"#, options: [.caseInsensitive])

        static func make(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
            // The patterns are literals of this file: a failure is a programming error caught by the tests.
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: pattern, options: options)
        }
    }

    private static func contentID(of reference: String) -> String? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 4, trimmed.prefix(4).lowercased() == "cid:" else { return nil }
        let raw = HTMLAttributes.decodeEntities(String(trimmed.dropFirst(4)))
        return raw.removingPercentEncoding ?? raw
    }

    private static func rewriteTag(_ tag: String, toURL: (String) -> String?) -> String? {
        guard tag.range(of: "cid:", options: .caseInsensitive) != nil else { return nil }
        return HTMLAttributes.replace(Patterns.attribute, in: tag) { attribute in
            guard let match = Patterns.attribute.firstMatch(in: attribute, range: NSRange(attribute.startIndex..., in: attribute)),
                  let nameRange = Range(match.range(at: 1), in: attribute) else { return nil }
            let name = attribute[nameRange].lowercased()
            let doubleQuoted = Range(match.range(at: 2), in: attribute)
            let quote = doubleQuoted != nil ? "\"" : "'"
            guard let valueRange = doubleQuoted ?? Range(match.range(at: 3), in: attribute) else { return nil }
            let value = String(attribute[valueRange])
            let rewritten: String?
            switch name {
            case "src", "background", "poster":
                rewritten = contentID(of: value).flatMap(toURL)
            case "srcset":
                rewritten = rewriteSrcset(value, toURL: toURL)
            default:
                rewritten = rewriteStyleValue(value, toURL: toURL)
            }
            guard let rewritten else { return nil }
            return "\(name)=\(quote)\(rewritten)\(quote)"
        }
    }

    private static func rewriteSrcset(_ value: String, toURL: (String) -> String?) -> String? {
        var changed = false
        let candidates = value.split(separator: ",", omittingEmptySubsequences: false).map { candidate -> String in
            let parts = candidate.trimmingCharacters(in: .whitespaces).split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let first = parts.first, let id = contentID(of: String(first)), let url = toURL(id) else {
                return candidate.trimmingCharacters(in: .whitespaces)
            }
            changed = true
            return ([url] + parts.dropFirst().map(String.init)).joined(separator: " ")
        }
        return changed ? candidates.joined(separator: ", ") : nil
    }

    private static func rewriteStyleValue(_ value: String, toURL: (String) -> String?) -> String? {
        let result = HTMLAttributes.replace(Patterns.cssURL, in: value) { rewriteCSSURL($0, toURL: toURL) }
        return result == value ? nil : result
    }

    private static func rewriteCSSURL(_ text: String, toURL: (String) -> String?) -> String? {
        guard let match = Patterns.cssURL.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        for group in 1...3 {
            guard let range = Range(match.range(at: group), in: text) else { continue }
            guard let id = contentID(of: String(text[range])), let url = toURL(id) else { return nil }
            return "url(\(url))"
        }
        return nil
    }
}
