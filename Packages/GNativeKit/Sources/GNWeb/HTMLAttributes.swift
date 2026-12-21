import Foundation

/// Small helpers over tag text. Not an HTML parser: they only read and rewrite attributes of one tag and walk the
/// tags of a string, which is all that the clean-up and the `cid:` rewrite need (the CSP is the real wall).
enum HTMLAttributes {
    private static let attributePattern = #"(?<![\w-])NAME\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#

    private static func regex(for name: String) -> NSRegularExpression? {
        let pattern = attributePattern.replacingOccurrences(of: "NAME", with: NSRegularExpression.escapedPattern(for: name))
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    static func value(of name: String, in tag: String) -> String? {
        guard let match = regex(for: name)?.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for group in 1...3 {
            if let range = Range(match.range(at: group), in: tag) { return String(tag[range]) }
        }
        return nil
    }

    static func setting(_ name: String, to value: String, in tag: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "&quot;")
        let replacement = "\(name)=\"\(escaped)\""
        if let expression = regex(for: name), let match = expression.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
           let range = Range(match.range, in: tag) {
            return tag.replacingCharacters(in: range, with: replacement)
        }
        guard let close = tag.lastIndex(of: ">") else { return tag }
        let insertion = tag[tag.index(before: close)] == "/" ? tag.index(before: close) : close
        return tag.replacingCharacters(in: insertion..<insertion, with: " \(replacement)")
    }

    static func removing(_ name: String, in tag: String) -> String {
        guard let expression = regex(for: name), let match = expression.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let range = Range(match.range, in: tag) else { return tag }
        return tag.replacingCharacters(in: range, with: "")
    }

    /// Rewrites every start tag `<name …>` through `transform` (`nil` keeps the tag).
    static func replaceTags(named name: String, in html: String, transform: (String) -> String?) -> String {
        let pattern = "<\(NSRegularExpression.escapedPattern(for: name))(?=[\\s/>])[^>]*>"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return html }
        return replace(expression, in: html) { transform($0) }
    }

    /// Replaces every match of `expression` by what `transform` returns for its text (`nil` keeps it).
    static func replace(_ expression: NSRegularExpression, in text: String, transform: (String) -> String?) -> String {
        let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        var result = ""
        var cursor = text.startIndex
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            result += text[cursor..<range.lowerBound]
            let original = String(text[range])
            result += transform(original) ?? original
            cursor = range.upperBound
        }
        result += text[cursor...]
        return result
    }

    /// Decodes the entities that show up in URLs inside attributes (the five named ones and the numeric ones).
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        guard let expression = try? NSRegularExpression(pattern: "&(#[xX][0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);") else { return text }
        return replace(expression, in: text) { entity in
            let body = String(entity.dropFirst().dropLast())
            switch body {
            case "amp": return "&"
            case "lt": return "<"
            case "gt": return ">"
            case "quot": return "\""
            case "apos": return "'"
            default:
                let digits = body.dropFirst()
                let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            }
        }
    }
}
