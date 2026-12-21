import Foundation

/// Cleans the HTML of a message that goes inside a reply or forward quote: a whitelist of tags, attributes, URL schemes and CSS
/// properties. The result is a fragment (no `html/head/body`), balanced and idempotent. Nothing that executes survives
/// (scripts, handlers, `url()` in styles, forms, frames); images keep `http(s)`, `cid:` and raster `data:` sources, as the original message had them.
public enum QuotedHTMLSanitizer {
    /// Beyond this size the quote falls back to plain text (a 20 MB newsletter must not freeze the editor).
    public static let maxHTMLBytes = 1 << 20
    static let fallbackTextBytes = 64 << 10

    private static let allowedTags: Set<String> = [
        "a", "abbr", "acronym", "article", "aside", "b", "bdi", "bdo", "big", "blockquote", "br", "caption", "center", "cite", "code",
        "col", "colgroup", "data", "dd", "del", "details", "dfn", "div", "dl", "dt", "em", "figcaption", "figure", "font", "footer",
        "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "i", "img", "ins", "kbd", "li", "map", "mark", "nav", "ol", "p",
        "pre", "q", "rp", "rt", "rtc", "ruby", "s", "samp", "small", "span", "strike", "strong", "sub", "summary", "sup", "table",
        "tbody", "td", "tfoot", "th", "thead", "time", "tr", "tt", "u", "ul", "var", "wbr",
    ]
    private static let droppedWithContent: Set<String> = [
        "script", "style", "head", "title", "template", "svg", "math", "iframe", "object", "embed", "noscript",
    ]
    private static let voidTags: Set<String> = ["br", "hr", "img", "col", "wbr", "area"]
    private static let allowedAttributes: Set<String> = [
        "style", "class", "dir", "lang", "title", "align", "valign", "bgcolor", "width", "height", "border", "cellpadding",
        "cellspacing", "colspan", "rowspan", "nowrap", "color", "face", "size",
    ]
    private static let allowedSchemes: Set<String> = ["http", "https", "mailto", "tel", "cid"]
    private static let rasterTypes: Set<String> = ["png", "jpeg", "jpg", "gif", "webp", "bmp"]
    private static let allowedStyleProperties: [String] = [
        "color", "background", "background-color", "font", "letter-spacing", "line-height", "text-", "vertical-align", "white-space",
        "word-", "direction", "unicode-bidi", "margin", "padding", "border", "width", "height", "max-", "min-", "display",
        "list-style", "table-layout", "caption-side", "empty-cells", "box-sizing", "float", "clear",
    ]
    private static let forbiddenStyleText = [
        "url(", "expression", "@import", "javascript:", "vbscript:", "behavior", "-moz-binding", "\\", "/*", "<", "&#",
    ]

    public static func sanitize(_ html: String) -> String {
        if html.utf8.count > maxHTMLBytes {
            let text = HTMLText.visibleText(html)
            return HTMLText.plainTextToHTML(truncate(text, bytes: fallbackTextBytes))
        }
        var cleaner = Cleaner()
        for token in HTMLText.scan(html) { cleaner.consume(token) }
        return cleaner.finish()
    }

    /// Walks the tokens once, keeping the open allowed tags on a stack so the output is balanced.
    private struct Cleaner {
        var out = ""
        var stack: [String] = []
        var skipping: (name: String, depth: Int)?

        mutating func consume(_ token: HTMLText.Token) {
            if skipping != nil {
                skip(token)
                return
            }
            switch token {
            case let .text(text): out += HTMLText.escapeText(HTMLText.decodeEntities(text))
            case let .open(name, attributes, selfClosing, closed):
                // A tag the input never closed (cut at the end) is dropped, as browsers do.
                if closed { open(name, attributes, selfClosing: selfClosing) }
            case let .close(name): close(name)
            case .ignored: break
            }
        }

        private mutating func skip(_ token: HTMLText.Token) {
            guard var current = skipping else { return }
            switch token {
            case let .open(name, _, selfClosing, _) where name == current.name && !selfClosing:
                current.depth += 1
            case let .close(name) where name == current.name:
                current.depth -= 1
            default: return
            }
            skipping = current.depth == 0 ? nil : current
        }

        private mutating func open(_ name: String, _ attributes: String, selfClosing: Bool) {
            if QuotedHTMLSanitizer.droppedWithContent.contains(name) {
                if !selfClosing, name != "embed" { skipping = (name, 1) }
            } else if QuotedHTMLSanitizer.allowedTags.contains(name) {
                out += "<\(name)\(QuotedHTMLSanitizer.cleanAttributes(name, attributes))>"
                if !QuotedHTMLSanitizer.voidTags.contains(name) { stack.append(name) }
            }
        }

        private mutating func close(_ name: String) {
            guard QuotedHTMLSanitizer.allowedTags.contains(name), !QuotedHTMLSanitizer.voidTags.contains(name),
                  let index = stack.lastIndex(of: name) else { return }
            while stack.count > index { out += "</\(stack.removeLast())>" }
        }

        mutating func finish() -> String {
            while let name = stack.popLast() { out += "</\(name)>" }
            return out.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func truncate(_ text: String, bytes: Int) -> String {
        var total = 0
        var out = ""
        for char in text {
            total += String(char).utf8.count
            if total > bytes { break }
            out.append(char)
        }
        return out
    }

    // MARK: - Attributes

    private static func cleanAttributes(_ tag: String, _ text: String) -> String {
        var out = ""
        var seen = Set<String>()
        for (name, value) in HTMLText.parseAttributes(text) where !seen.contains(name) {
            var kept: String?
            switch name {
            case "href" where tag == "a":
                kept = allowedURL(value, allowData: false)
            case "src" where tag == "img":
                kept = allowedURL(value, allowData: true)
            case "alt" where tag == "img":
                kept = value
            case "style":
                kept = cleanStyle(value)
            case _ where name.hasPrefix("data-") && name.count > 5:
                kept = value
            case _ where allowedAttributes.contains(name):
                kept = value
            default:
                kept = nil
            }
            guard let kept else { continue }
            seen.insert(name)
            out += " \(name)=\"\(HTMLText.escapeAttribute(kept))\""
        }
        return out
    }

    private static func allowedURL(_ value: String, allowData: Bool) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // Browsers ignore tabs and line breaks inside a scheme ("java\tscript:").
        let compact = String(trimmed.unicodeScalars.filter { $0.value > 0x20 && $0.value != 0x7F })
        guard let colon = compact.firstIndex(of: ":") else { return nil }
        let scheme = compact[..<colon].lowercased()
        if compact[..<colon].contains(where: { "/?#".contains($0) }) { return nil }
        if scheme == "data" {
            guard allowData else { return nil }
            let rest = compact[compact.index(after: colon)...].lowercased()
            guard rest.hasPrefix("image/") else { return nil }
            let kind = rest.dropFirst(6).prefix { $0 != ";" && $0 != "," }
            return rasterTypes.contains(String(kind)) ? trimmed : nil
        }
        return allowedSchemes.contains(scheme) ? trimmed : nil
    }

    private static func cleanStyle(_ value: String) -> String? {
        var kept: [String] = []
        for declaration in value.split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let property = declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let setting = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            let lower = (property + ":" + setting).lowercased()
            guard !property.isEmpty, !setting.isEmpty,
                  allowedStyleProperties.contains(where: { allowed in
                      allowed.hasSuffix("-") ? property.hasPrefix(allowed) : (property == allowed || property.hasPrefix(allowed + "-"))
                  }),
                  !forbiddenStyleText.contains(where: { lower.contains($0) }) else { continue }
            kept.append("\(property):\(setting)")
        }
        return kept.isEmpty ? nil : kept.joined(separator: ";")
    }
}
