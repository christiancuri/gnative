import Foundation

extension HTMLText {
    private static let blockElements: Set<String> = [
        "div", "p", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "table", "tr", "blockquote", "pre", "section", "article",
        "header", "footer", "nav", "aside", "form", "fieldset", "address", "dl", "dt", "dd", "center", "hr", "figure", "figcaption", "main",
    ]
    private static let paragraphElements: Set<String> = ["p", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "ul", "ol", "table"]
    static let hiddenElements: Set<String> = ["script", "style", "head", "title", "template"]

    /// How many levels of `> ` the text writes: a hostile chain of nested blockquotes must not turn each line into megabytes.
    static let maxQuoteMarkers = 16

    /// Converts HTML to plain text in the style of Gmail's `text/plain` alternative: blocks and `<br>` become line breaks,
    /// list items `* item`, blockquotes lines with `> `, links `text <url>`, images with alt `[image: alt]`.
    public static func toText(_ html: String) -> String {
        var writer = TextWriter()
        for token in scan(html) {
            switch token {
            case let .text(text): writer.pushText(decodeEntities(text))
            case let .open(name, attributes, selfClosing, _):
                writer.open(name, attributes)
                if selfClosing { writer.close(name) }
            case let .close(name): writer.close(name)
            case .ignored: break
            }
        }
        return writer.finish()
    }

    /// The visible text of an HTML fragment (no tags, entities decoded, whitespace collapsed).
    static func visibleText(_ html: String) -> String {
        var out = ""
        var hidden = 0
        for token in scan(html) {
            switch token {
            case let .text(text) where hidden == 0: out += decodeEntities(text)
            case let .open(name, _, _, _) where hiddenElements.contains(name): hidden += 1
            case let .close(name) where hiddenElements.contains(name): hidden = max(0, hidden - 1)
            default: break
            }
        }
        return out.split(whereSeparator: { $0.isWhitespace || $0 == "\u{200B}" || $0 == "\u{FEFF}" }).joined(separator: " ")
    }

    private struct TextWriter {
        var out: [UInt8] = []
        var atLineStart = true
        var pendingSpace = false
        var pendingBlank: Int?
        var quoteDepth = 0
        var preDepth = 0
        var hiddenDepth = 0
        var links: [(href: String?, start: Int)] = []

        var prefix: [UInt8] { Array(String(repeating: "> ", count: min(quoteDepth, HTMLText.maxQuoteMarkers)).utf8) }

        /// The line being written, without the quote markers.
        var currentLine: ArraySlice<UInt8> {
            let start = (out.lastIndex(of: 0x0A).map { $0 + 1 }) ?? 0
            return out[start...].drop { $0 == 0x3E || $0 == 0x20 }
        }

        mutating func endLine() {
            // A line that is only "--" is the signature delimiter, which plain text writes as "-- ".
            if currentLine.elementsEqual([0x2D, 0x2D]) { out.append(0x20) }
            out.append(0x0A)
            atLineStart = true
        }

        mutating func lineBreak() {
            pendingSpace = false
            if !atLineStart { endLine() }
        }

        mutating func blankLine() {
            lineBreak()
            pendingBlank = quoteDepth
        }

        mutating func beginLineIfNeeded() {
            guard atLineStart else { return }
            if let depth = pendingBlank {
                pendingBlank = nil
                if !out.isEmpty {
                    var marker = Array(String(repeating: "> ", count: min(depth, HTMLText.maxQuoteMarkers)).utf8)
                    while marker.last == 0x20 { marker.removeLast() }
                    let tail = [0x0A] + marker + [0x0A]
                    if !(out.count >= tail.count && out.suffix(tail.count).elementsEqual(tail)) {
                        out += marker
                        out.append(0x0A)
                    }
                }
            }
            out += prefix
            atLineStart = false
        }

        mutating func pushText(_ text: String) {
            guard hiddenDepth == 0, !text.isEmpty else { return }
            if preDepth > 0 {
                let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
                for (index, line) in lines.enumerated() {
                    if index > 0 {
                        pendingSpace = false
                        out.append(0x0A)
                        atLineStart = true
                    }
                    if !line.isEmpty {
                        beginLineIfNeeded()
                        out += Array(line.utf8)
                    }
                }
                return
            }
            for scalar in text.unicodeScalars {
                if scalar == "\u{A0}" {
                    beginLineIfNeeded()
                    out.append(0x20)
                } else if scalar.properties.isWhitespace {
                    pendingSpace = true
                } else {
                    if pendingSpace, !atLineStart { out.append(0x20) }
                    pendingSpace = false
                    beginLineIfNeeded()
                    out += Array(String(scalar).utf8)
                }
            }
        }

        mutating func hardBreak() {
            pendingSpace = false
            if atLineStart {
                var marker = prefix
                while marker.last == 0x20 { marker.removeLast() }
                out += marker
            }
            endLine()
        }

        mutating func image(_ attributes: String) {
            let alt = (HTMLText.attribute(attributes, "alt") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !alt.isEmpty { pushText("[image: \(alt)]") }
        }

        mutating func openAnchor(_ attributes: String) {
            var href: String?
            if let value = HTMLText.attribute(attributes, "href")?.trimmingCharacters(in: .whitespacesAndNewlines) {
                let lower = value.lowercased()
                if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") { href = value }
            }
            links.append((href, out.count))
        }

        /// After the text of a link, appends its address unless the text already shows it.
        mutating func closeAnchor() {
            guard let link = links.popLast(), let href = link.href else { return }
            let shown = lossyUTF8(out[min(link.start, out.count)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let bare = href.hasPrefix("mailto:") ? String(href.dropFirst(7)) : href
            let same = shown == href || shown == bare || trimmingSlashes(shown) == trimmingSlashes(href)
            if !same, !shown.isEmpty { out += Array(" <\(href)>".utf8) }
        }

        private func trimmingSlashes(_ text: String) -> String {
            var result = text
            while result.hasSuffix("/") { result.removeLast() }
            return result
        }

        mutating func open(_ name: String, _ attributes: String) {
            if name == "body" { hiddenDepth = 0 }
            if HTMLText.hiddenElements.contains(name) {
                hiddenDepth += 1
                return
            }
            if hiddenDepth > 0 { return }
            switch name {
            case "br": hardBreak()
            case "img": image(attributes)
            case "a": openAnchor(attributes)
            case "li":
                lineBreak()
                beginLineIfNeeded()
                out += Array("* ".utf8)
            case "td", "th":
                pendingSpace = true
            case "blockquote":
                blankLine()
                quoteDepth += 1
            case "pre":
                blankLine()
                preDepth += 1
            default:
                if HTMLText.paragraphElements.contains(name) { blankLine() } else if HTMLText.blockElements.contains(name) { lineBreak() }
            }
        }

        mutating func close(_ name: String) {
            if HTMLText.hiddenElements.contains(name) {
                hiddenDepth = max(0, hiddenDepth - 1)
                return
            }
            if hiddenDepth > 0 { return }
            switch name {
            case "a": closeAnchor()
            case "blockquote":
                lineBreak()
                quoteDepth = max(0, quoteDepth - 1)
                blankLine()
            case "pre":
                preDepth = max(0, preDepth - 1)
                blankLine()
            default:
                if HTMLText.paragraphElements.contains(name) { blankLine() } else if HTMLText.blockElements.contains(name) { lineBreak() }
            }
        }

        func finish() -> String {
            var bytes = out
            while let last = bytes.last, last == 0x0A || last == 0x20 { bytes.removeLast() }
            return lossyUTF8(bytes)
        }
    }
}
