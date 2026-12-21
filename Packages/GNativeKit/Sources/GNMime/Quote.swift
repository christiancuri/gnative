import Foundation

/// What kind of quote was recognized.
public enum QuoteKind: Equatable, Sendable {
    /// `div`/`blockquote` with the `gmail_quote` class.
    case gmail
    /// `<blockquote type="cite">` (Apple Mail and others).
    case cite
    /// `<div class="moz-cite-prefix">` (Thunderbird).
    case thunderbird
    /// Outlook markers.
    case outlook
    /// `yahoo_quoted`.
    case yahoo
    /// A plain `<blockquote>` right after an attribution line.
    case blockquote
    /// Text lines starting with `>`.
    case textPrefix
    /// An attribution line ("On ... wrote:") followed by `>` lines.
    case textAttribution
    /// `-----Original Message-----` or the Outlook header block.
    case textSeparator
}

/// A message split into its new body and the quote.
public struct QuoteSplit: Equatable, Sendable {
    /// The new part (the whole message when there is no quote).
    public var body: String
    /// The quote, from the cut point on.
    public var quoted: String?
    public var kind: QuoteKind?
}

/// Quoted-text detection for the "Show quoted text" fold of the conversation viewer. Heuristic: it returns one cut point, and
/// everything after it (the "On ... wrote:" line included) is the quote.
///
/// Not a quote: a forward (the forwarded content is the message), and a message that would be all quote (nothing visible before
/// the cut point), so the whole message is never hidden.
public enum QuoteDetector {
    public static func splitHTML(_ html: String) -> QuoteSplit {
        let bytes = Array(html.utf8)
        guard let (start, kind) = findQuoteHTML(bytes), !HTMLText.visibleText(lossyUTF8(bytes[..<start])).isEmpty else {
            return QuoteSplit(body: html, quoted: nil, kind: nil)
        }
        return QuoteSplit(body: lossyUTF8(bytes[..<start]), quoted: lossyUTF8(bytes[start...]), kind: kind)
    }

    /// What the user wrote in a reply or forward draft: the visible text before the quote (all of it when there is no quote), and whether
    /// a quote is there. A draft that holds only the quoted original has no text ("empty draft").
    public static func draftText(html: String) -> (text: String, hasQuote: Bool) {
        let bytes = Array(html.utf8)
        guard let (start, _) = findQuoteHTML(bytes) else { return (HTMLText.visibleText(html), false) }
        return (HTMLText.visibleText(lossyUTF8(bytes[..<start])), true)
    }

    public static func splitText(_ text: String) -> QuoteSplit {
        let bytes = Array(text.utf8)
        guard let (start, kind) = findQuoteText(text),
              !lossyUTF8(bytes[..<start]).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return QuoteSplit(body: text, quoted: nil, kind: nil)
        }
        return QuoteSplit(body: lossyUTF8(bytes[..<start]), quoted: lossyUTF8(bytes[start...]), kind: kind)
    }

    public static func hasQuotedHTML(_ html: String) -> Bool { splitHTML(html).quoted != nil }
    public static func hasQuotedText(_ text: String) -> Bool { splitText(text).quoted != nil }

    // MARK: - Attribution ("On ... wrote:")

    private static let wroteWords = [
        "wrote", "escreveu", "escribió", "escribio", "a écrit", "a ecrit", "schrieb", "ha scritto", "schreef", "написал", "napsal",
        "napisał", "napisala", "skrev", "kirjoitti", "写道", "寫道", "書きました", "작성", "yazdı",
    ]

    private static let attributionStarts = [
        "on ", "em ", "el ", "le ", "am ", "il ", "op ", "den ", "dne ", "w dniu ", "в ", "kl. ", "i går ", "on\u{a0}",
    ]

    private static func endsWithColon(_ lower: String) -> Bool { lower.hasSuffix(":") || lower.hasSuffix("：") }

    /// True when the text (one or more lines already joined) is an attribution line.
    private static func isAttribution(_ joined: String) -> Bool {
        let line = joined.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = line.lowercased()
        guard endsWithColon(lower), line.count <= 400, wroteWords.contains(where: lower.contains) else { return false }
        // CJK usually starts with the date, without the "On ".
        let cjk = ["写道", "寫道", "書きました", "작성"].contains(where: lower.contains)
        return cjk || attributionStarts.contains(where: lower.hasPrefix)
    }

    /// True when the text ends with an attribution phrase ("... wrote:"): decides whether a bare blockquote is a quote.
    private static func textEndsWithAttribution(_ text: String) -> Bool {
        let lower = String(text.suffix(300)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard endsWithColon(lower) else { return false }
        if wroteWords.contains(where: { lower.hasSuffix("\($0):") || lower.hasSuffix("\($0) :") || lower.hasSuffix("\($0)：") }) { return true }
        return lower.contains("schrieb") || lower.contains("schreef")
    }

    // MARK: - HTML

    private static let attributionWindow = 4_096
    private static let forwardProbeBytes = 4_096
    private static let forwardProbeChars = 64
    private static let tailChars = 512

    private static func hasClass(_ attributes: String, _ wanted: String) -> Bool {
        guard let classes = HTMLText.attribute(attributes, "class") else { return false }
        return classes.split(whereSeparator: { $0.isWhitespace }).contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
    }

    /// The strip Outlook puts before the "From:/Sent:/To:/Subject:" block.
    private static func isOutlookHeaderBorder(_ attributes: String) -> Bool {
        guard let style = HTMLText.attribute(attributes, "style") else { return false }
        let compact = String(style.filter { !$0.isWhitespace }).lowercased()
        return compact.contains("border-top:solid#e1e1e1") || compact.contains("border-top:solid#b5c4df")
    }

    private static func quoteKind(of name: String, _ attributes: String) -> QuoteKind? {
        if hasClass(attributes, "gmail_quote") || hasClass(attributes, "gmail_quote_container") { return .gmail }
        if hasClass(attributes, "yahoo_quoted") { return .yahoo }
        if hasClass(attributes, "moz-cite-prefix") { return .thunderbird }
        if name == "blockquote", HTMLText.attribute(attributes, "type")?.caseInsensitiveCompare("cite") == .orderedSame { return .cite }
        if let id = HTMLText.attribute(attributes, "id")?.lowercased(), id.contains("divrplyfwdmsg") || id == "appendonsend" { return .outlook }
        if hasClass(attributes, "OutlookMessageHeader") { return .outlook }
        if name == "div", isOutlookHeaderBorder(attributes) { return .outlook }
        return nil
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C }

    private static func asciiLower(_ bytes: ArraySlice<UInt8>) -> [UInt8] {
        bytes.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 32 : $0 }
    }

    /// If the previous element (ignoring spaces) is the `<hr>` Outlook puts before the quoted header, its position.
    private static func outlookHRBefore(_ bytes: [UInt8], _ start: Int) -> Int? {
        var end = start
        while end > 0, isSpace(bytes[end - 1]) { end -= 1 }
        guard let open = bytes[..<end].lastIndex(of: 0x3C), end - open > 3, bytes[end - 1] == 0x3E else { return nil }
        let tag = asciiLower(bytes[(open + 1)..<end])
        return tag.starts(with: [0x68, 0x72]) ? open : nil
    }

    /// Extends the cut point backwards to the element that holds only the attribution line right before it.
    private static func extendToAttribution(_ bytes: [UInt8], _ start: Int) -> Int {
        var windowStart = max(0, start - attributionWindow)
        while windowStart < start, bytes[windowStart] & 0xC0 == 0x80 { windowStart += 1 }
        let lower = asciiLower(bytes[windowStart..<start])
        let candidates = ["<div", "<p ", "<p>"].compactMap { lastIndex(of: Array($0.utf8), in: lower) }
        guard let at = candidates.max() else { return start }
        let between = HTMLText.visibleText(lossyUTF8(bytes[(windowStart + at)..<start]))
        return between.count <= 400 && textEndsWithAttribution(between) ? windowStart + at : start
    }

    private static func lastIndex(of pattern: [UInt8], in haystack: [UInt8]) -> Int? {
        guard haystack.count >= pattern.count else { return nil }
        var index = haystack.count - pattern.count
        while index >= 0 {
            if haystack[index..<(index + pattern.count)].elementsEqual(pattern) { return index }
            index -= 1
        }
        return nil
    }

    /// The first visible characters from `from` on (a bounded window), whitespace collapsed.
    private static func visiblePrefix(_ bytes: [UInt8], from: Int) -> String {
        var end = min(bytes.count, from + forwardProbeBytes)
        while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end += 1 }
        return String(HTMLText.visibleText(lossyUTF8(bytes[from..<end])).prefix(forwardProbeChars))
    }

    private static func findQuoteHTML(_ bytes: [UInt8]) -> (Int, QuoteKind)? {
        var tail = ""
        var hidden = 0
        for (token, start) in HTMLText.scanWithOffsets(bytes) {
            switch token {
            case let .text(text) where hidden == 0:
                tail += HTMLText.decodeEntities(text)
                if tail.utf8.count > tailChars * 8 { tail = String(tail.suffix(tailChars)) }
            case let .close(name) where HTMLText.hiddenElements.contains(name):
                hidden = max(0, hidden - 1)
            case let .open(name, attributes, selfClosing, _):
                if HTMLText.hiddenElements.contains(name) {
                    if !selfClosing { hidden += 1 }
                    continue
                }
                guard hidden == 0 else { continue }
                var kind = quoteKind(of: name, attributes)
                // Without its own markup: only a quote if the attribution line comes right before.
                if kind == nil, name == "blockquote", textEndsWithAttribution(tail) { kind = .blockquote }
                guard let kind else { continue }
                var at = start
                switch kind {
                case .outlook: at = outlookHRBefore(bytes, at) ?? at
                case .cite, .blockquote: at = extendToAttribution(bytes, at)
                default: break
                }
                // A forward is not a quote.
                if visiblePrefix(bytes, from: at).lowercased().hasPrefix("---------- forwarded message") { continue }
                return (at, kind)
            default: break
            }
        }
        return nil
    }

    // MARK: - Text

    private struct Line {
        var start: Int
        var text: String
    }

    private static func lines(of text: String) -> [Line] {
        var result: [Line] = []
        let bytes = Array(text.utf8)
        var start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count, bytes[end] != 0x0A { end += 1 }
            var content = end
            while content > start, bytes[content - 1] == 0x0D || bytes[content - 1] == 0x0A { content -= 1 }
            result.append(Line(start: start, text: lossyUTF8(bytes[start..<content])))
            start = min(end + 1, bytes.count)
            if end >= bytes.count { break }
        }
        return result
    }

    private static func isQuotedLine(_ line: String) -> Bool {
        line.drop { $0 == " " || $0 == "\t" }.first == ">"
    }

    private static let headerFields: Set<String> = [
        "from", "sent", "date", "to", "cc", "subject", "de", "enviado", "enviada", "para", "assunto", "data", "von", "gesendet", "an",
        "betreff", "datum", "da", "inviato", "a", "oggetto", "objet", "envoyé", "à", "objeto", "enviado el",
    ]

    private static func headerName(_ line: String) -> String {
        let trimmed = line.drop { $0 == "*" || $0 == " " }
        guard let colon = trimmed.firstIndex(of: ":") else { return "" }
        return trimmed[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "*")).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func isHeaderLine(_ line: String) -> Bool {
        let name = headerName(line)
        return !name.isEmpty && headerFields.contains(name)
    }

    private static let originalMessageTitles: Set<String> = [
        "original message", "mensagem original", "mensaje original", "message d'origine", "ursprüngliche nachricht", "messaggio originale",
    ]

    private static func isOriginalMessageSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let dashes = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-")).trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("--"), originalMessageTitles.contains(dashes) { return true }
        return trimmed.utf8.count >= 20 && trimmed.allSatisfy { $0 == "_" }
    }

    private static func isForwardSeparator(_ line: String) -> Bool {
        let core = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "-")).trimmingCharacters(in: .whitespaces)
        return ["forwarded message", "mensagem encaminhada", "mensaje reenviado"].contains { core.hasPrefix($0) }
    }

    private static let senderNames: Set<String> = ["from", "de", "von", "da"]
    private static let subjectNames: Set<String> = ["subject", "assunto", "betreff", "oggetto", "objet", "objeto"]

    private static func findQuoteText(_ text: String) -> (Int, QuoteKind)? {
        let all = lines(of: text)
        var index = 0
        while index < all.count {
            let line = all[index].text
            if let found = attributionQuote(all, index) { return found }
            if isQuotedLine(line) {
                var end = index
                while end < all.count, isQuotedLine(all[end].text) { end += 1 }
                let reachesEnd = all[end...].allSatisfy { $0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                if end - index >= 2 || reachesEnd { return (all[index].start, .textPrefix) }
                index = end
                continue
            }
            if isOriginalMessageSeparator(line) {
                let headersFollow = all[(index + 1)...].lazy.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                    .prefix(3).filter { isHeaderLine($0.text) }.count >= 2
                if headersFollow || line.trimmingCharacters(in: .whitespaces).hasPrefix("--") { return (all[index].start, .textSeparator) }
            }
            // Outlook header block without separator: From/Sent/To/Subject in sequence (the header of a forward does not count).
            let afterForward = index > 0 && isForwardSeparator(all[index - 1].text)
            if isHeaderLine(line), !afterForward {
                var block = 0
                while index + block < all.count, isHeaderLine(all[index + block].text) { block += 1 }
                let names = all[index..<(index + block)].map { headerName($0.text) }
                if senderNames.contains(names[0]), block >= 3, names.contains(where: subjectNames.contains) {
                    let startsAtSeparator = index > 0 && isOriginalMessageSeparator(all[index - 1].text)
                    return (startsAtSeparator ? all[index - 1].start : all[index].start, .textSeparator)
                }
                // Not Outlook's block: skip it whole (thousands of "Field: value" lines must not be revisited one by one).
                index += max(block, 1)
                continue
            }
            index += 1
        }
        return nil
    }

    /// An attribution (up to three lines) followed by quoted lines.
    private static func attributionQuote(_ all: [Line], _ index: Int) -> (Int, QuoteKind)? {
        guard !isQuotedLine(all[index].text) else { return nil }
        for span in 1...3 where index + span <= all.count {
            let parts = all[index..<(index + span)].map { $0.text.trimmingCharacters(in: .whitespaces) }
            // A wrapped attribution has no blank lines in the middle (nor starts with one).
            if parts.contains(where: \.isEmpty) { break }
            if isAttribution(parts.joined(separator: " ")),
               let next = all[(index + span)...].first(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }),
               isQuotedLine(next.text) {
                return (all[index].start, .textAttribution)
            }
        }
        return nil
    }
}
