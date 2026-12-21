import Foundation

extension RGBColor {
    /// OKLab coordinates (Björn Ottosson's matrices).
    var oklab: (lightness: Double, a: Double, b: Double) {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let r = linear(red), g = linear(green), b = linear(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    init(lightness: Double, a: Double, b: Double) {
        func encode(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055
        }
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        self.init(
            red: encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        )
    }

    var chroma: Double {
        let lab = oklab
        return (lab.a * lab.a + lab.b * lab.b).squareRoot()
    }

    /// The same hue with another OKLab lightness and chroma scaled by chromaScale.
    func recoloured(lightness: Double, chromaScale: Double) -> RGBColor {
        let lab = oklab
        return RGBColor(lightness: lightness, a: lab.a * chromaScale, b: lab.b * chromaScale)
    }
}

/// True dark adaptation of a light mail, in one static pass (JavaScript is off in the message view): light, low-chroma
/// backgrounds become near-black, dark low-chroma text becomes light, light borders become subtle, and saturated brand
/// colours (buttons, links) keep their hue and chroma. Images are never touched. The contrast repair runs afterwards and
/// adjusts the lightness of anything that still reads badly (a light brand button keeps dark text, say).
/// A mail that already ships dark styles (a dark outer background or a prefers-color-scheme: dark rule) passes through.
enum DarkAdaptation {
    private enum Role { case background, text, border }

    private static let declaration = try? NSRegularExpression(
        pattern: #"(?<![\w-])(background(?:-color)?|color|border(?:-[a-z]+)*|outline(?:-color)?)\s*:\s*[^;{}"]+"#, options: [.caseInsensitive]
    )
    private static let colourToken = try? NSRegularExpression(
        pattern: #"#[0-9a-fA-F]{3,8}\b|(?:rgba?|hsla?)\([^)]*\)|\b(?:[a-zA-Z]{3,})\b"#
    )
    private static let styleBlock = try? NSRegularExpression(
        pattern: "(<style\\b[^>]*>)(.*?)(</style\\s*>)", options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let startTag = try? NSRegularExpression(pattern: #"<[a-zA-Z][a-zA-Z0-9]*(?:"[^"]*"|'[^']*'|[^>"'])*>"#)
    private static let surfaceTags = ["table", "tr", "td", "th", "div", "center", "body", "section"]

    /// - Parameter pageBackground: what the message sits on; style-sheet link and accent colours are lightened to read on it.
    static func adapt(_ html: String, pageBackground: RGBColor = RGBColor(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255)) -> String {
        guard !shipsDarkStyles(html), !isAlreadyDark(html) else { return html }
        var result = html
        if let styleBlock {
            result = HTMLAttributes.replace(styleBlock, in: result) { block in
                guard let match = styleBlock.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)),
                      let open = Range(match.range(at: 1), in: block), let sheet = Range(match.range(at: 2), in: block),
                      let close = Range(match.range(at: 3), in: block) else { return nil }
                return String(block[open]) + mapDeclarations(String(block[sheet]), page: pageBackground) + String(block[close])
            }
        }
        guard let startTag else { return result }
        return HTMLAttributes.replace(startTag, in: result) { tag in adaptTag(tag, page: pageBackground) }
    }

    // MARK: Detection

    static func shipsDarkStyles(_ html: String) -> Bool {
        html.range(of: #"prefers-color-scheme\s*:\s*dark"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The first surface that sets a background (document order, outermost first) is dark.
    static func isAlreadyDark(_ html: String) -> Bool {
        guard let startTag else { return false }
        for match in startTag.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html) else { continue }
            let tag = String(html[range])
            let name = tag.dropFirst().prefix { $0.isLetter || $0.isNumber }.lowercased()
            guard surfaceTags.contains(name), let paint = ownBackground(of: tag) else { continue }
            if case .solid(let colour) = paint { return colour.oklab.lightness < 0.4 }
        }
        return false
    }

    private static func ownBackground(of tag: String) -> ParsedColor? {
        if let style = HTMLAttributes.value(of: "style", in: tag).map(HTMLAttributes.decodeEntities), let declaration,
           let match = declaration.matches(in: style, range: NSRange(style.startIndex..., in: style)).first(where: { match in
               guard let range = Range(match.range, in: style) else { return false }
               return style[range].lowercased().hasPrefix("background")
           }), let range = Range(match.range, in: style), let colon = style[range].firstIndex(of: ":") {
            let value = style[style.index(after: colon)..<range.upperBound].trimmingCharacters(in: .whitespaces)
            for token in value.split(separator: " ") {
                if let parsed = CSSColorParser.parse(String(token)), parsed != .inherit { return parsed }
            }
        }
        if let attribute = HTMLAttributes.value(of: "bgcolor", in: tag), let parsed = CSSColorParser.parse(attribute), parsed != .inherit {
            return parsed
        }
        return nil
    }

    // MARK: Rewriting

    private static func adaptTag(_ tag: String, page: RGBColor) -> String {
        var result = tag
        let lowered = tag.lowercased()
        guard lowered.contains("color") || lowered.contains("background") || lowered.contains("border") else { return tag }
        if let style = HTMLAttributes.value(of: "style", in: result) {
            let decoded = HTMLAttributes.decodeEntities(style)
            let mapped = mapDeclarations(decoded, page: page)
            if mapped != decoded { result = HTMLAttributes.setting("style", to: mapped, in: result) }
        }
        for (attribute, role) in [("bgcolor", Role.background), ("bordercolor", .border)] {
            if let value = HTMLAttributes.value(of: attribute, in: result), let mapped = mapColour(value, role: role, page: page) {
                result = HTMLAttributes.setting(attribute, to: mapped, in: result)
            }
        }
        if lowered.hasPrefix("<font"), let value = HTMLAttributes.value(of: "color", in: result), let mapped = mapColour(value, role: .text, page: page) {
            result = HTMLAttributes.setting("color", to: mapped, in: result)
        }
        return result
    }

    /// Rewrites the colours of every colour-bearing declaration in a style attribute or style sheet text.
    private static func mapDeclarations(_ text: String, page: RGBColor) -> String {
        guard let declaration else { return text }
        return HTMLAttributes.replace(declaration, in: text) { match in
            guard let colon = match.firstIndex(of: ":") else { return nil }
            let name = match[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(match[match.index(after: colon)...])
            guard !value.contains("url("), !value.contains("gradient"), !value.contains("var(") else { return nil }
            let role: Role = name == "color" ? .text : name.hasPrefix("background") ? .background : .border
            return String(match[...colon]) + mapValue(value, role: role, page: page)
        }
    }

    private static func mapValue(_ value: String, role: Role, page: RGBColor) -> String {
        guard let colourToken else { return value }
        return HTMLAttributes.replace(colourToken, in: value) { token in mapColour(token, role: role, page: page) }
    }

    /// nil keeps the token as written (not a colour, a background with alpha, or a colour that needs no change).
    private static func mapColour(_ token: String, role: Role, page: RGBColor) -> String? {
        switch CSSColorParser.parse(token) {
        case .solid(let colour)?:
            return mapSolid(colour, role: role, page: page)?.hex
        case .translucent(let colour, let alpha)? where role == .text:
            // Text like rgba(0, 0, 0, 0.87): the colour is adapted, the alpha stays.
            guard let mapped = mapSolid(colour, role: role, page: page) else { return nil }
            func byte(_ value: Double) -> Int { Int((value * 255).rounded()) }
            return "rgba(\(byte(mapped.red)), \(byte(mapped.green)), \(byte(mapped.blue)), \(String(format: "%.2f", alpha)))"
        default:
            return nil
        }
    }

    private static func mapSolid(_ colour: RGBColor, role: Role, page: RGBColor) -> RGBColor? {
        let lab = colour.oklab
        let chroma = colour.chroma
        switch role {
        case .background where lab.lightness > 0.6 && chroma < 0.1:
            return colour.recoloured(lightness: 0.18 + (1 - lab.lightness) * 0.35, chromaScale: 0.5)
        case .text where lab.lightness < 0.6 && chroma < 0.08:
            return colour.recoloured(lightness: 0.93 - lab.lightness * 0.33, chromaScale: 1)
        case .border where lab.lightness > 0.6 && chroma < 0.1:
            return colour.recoloured(lightness: 0.30 + (1 - lab.lightness) * 0.1, chromaScale: 0.5)
        case .text where lab.lightness >= 0.6 || chroma >= 0.08:
            // Saturated accents (links, brand text) keep hue and chroma; only the lightness moves, as needed to read on the page.
            guard RGBColor.contrast(colour, page) < 7 else { return nil }
            return ContrastRepair.adjusted(colour, on: page, required: 7)
        default:
            return nil
        }
    }
}
