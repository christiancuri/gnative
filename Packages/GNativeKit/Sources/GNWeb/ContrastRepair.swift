import Foundation

/// An sRGB colour, components 0...1.
struct RGBColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    /// WCAG relative luminance.
    var luminance: Double {
        func channel(_ value: Double) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    var hex: String {
        func byte(_ value: Double) -> String { String(format: "%02x", Int((min(max(value, 0), 1) * 255).rounded())) }
        return "#" + byte(red) + byte(green) + byte(blue)
    }

    /// WCAG contrast ratio, 1...21.
    static func contrast(_ first: RGBColor, _ second: RGBColor) -> Double {
        let high = max(first.luminance, second.luminance)
        let low = min(first.luminance, second.luminance)
        return (high + 0.05) / (low + 0.05)
    }

    /// This colour at the given alpha over an opaque backdrop.
    func blended(alpha: Double, over backdrop: RGBColor) -> RGBColor {
        RGBColor(
            red: red * alpha + backdrop.red * (1 - alpha), green: green * alpha + backdrop.green * (1 - alpha),
            blue: blue * alpha + backdrop.blue * (1 - alpha)
        )
    }

    /// The same hue and saturation at another HSL lightness.
    func withLightness(_ target: Double) -> RGBColor {
        let parts = hsl
        return RGBColor.fromHSL(hue: parts.hue, saturation: parts.saturation, lightness: target)
    }

    var lightness: Double { hsl.lightness }

    private var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let lightness = (maximum + minimum) / 2
        let delta = maximum - minimum
        guard delta > 0 else { return (0, 0, lightness) }
        let saturation = delta / (1 - abs(2 * lightness - 1))
        var hue: Double
        if maximum == red {
            hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maximum == green {
            hue = (blue - red) / delta + 2
        } else {
            hue = (red - green) / delta + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        return (hue, saturation, lightness)
    }

    static func fromHSL(hue: Double, saturation: Double, lightness: Double) -> RGBColor {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let sector = hue / 60
        let secondary = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let triple: (Double, Double, Double)
        switch Int(sector) % 6 {
        case 0: triple = (chroma, secondary, 0)
        case 1: triple = (secondary, chroma, 0)
        case 2: triple = (0, chroma, secondary)
        case 3: triple = (0, secondary, chroma)
        case 4: triple = (secondary, 0, chroma)
        default: triple = (chroma, 0, secondary)
        }
        let offset = lightness - chroma / 2
        return RGBColor(red: triple.0 + offset, green: triple.1 + offset, blue: triple.2 + offset)
    }
}

/// What a CSS colour value means for the repair.
enum ParsedColor: Equatable {
    case solid(RGBColor)
    /// transparent, inherit, currentcolor, none: the value of the parent shows through.
    case inherit
    /// A colour with alpha below 1: it mixes with what is behind it.
    case translucent(RGBColor, Double)
    /// Not understood (var(), color(), a keyword): the effective colour cannot be known.
    case unknown
}

enum CSSColorParser {
    private static let named: [String: String] = [
        "black": "000000", "white": "ffffff", "gray": "808080", "grey": "808080", "silver": "c0c0c0", "red": "ff0000",
        "maroon": "800000", "yellow": "ffff00", "olive": "808000", "lime": "00ff00", "green": "008000", "aqua": "00ffff",
        "cyan": "00ffff", "teal": "008080", "blue": "0000ff", "navy": "000080", "fuchsia": "ff00ff", "magenta": "ff00ff",
        "purple": "800080", "orange": "ffa500", "whitesmoke": "f5f5f5", "lightgray": "d3d3d3", "lightgrey": "d3d3d3",
        "darkgray": "a9a9a9", "darkgrey": "a9a9a9", "dimgray": "696969", "dimgrey": "696969", "gainsboro": "dcdcdc",
        "ghostwhite": "f8f8ff", "snow": "fffafa", "ivory": "fffff0", "beige": "f5f5dc", "darkblue": "00008b",
        "darkgreen": "006400", "darkred": "8b0000", "slategray": "708090", "slategrey": "708090",
    ]

    /// nil when the token is not a colour at all (so the caller can look at the next token of a shorthand).
    static func parse(_ token: String) -> ParsedColor? {
        let text = token.trimmingCharacters(in: .whitespaces).lowercased()
        switch text {
        case "transparent", "inherit", "currentcolor", "initial", "unset", "none": return .inherit
        default: break
        }
        if text.hasPrefix("#") { return parseHex(String(text.dropFirst())) }
        if text.hasPrefix("rgb") { return parseFunction(text) }
        if text.hasPrefix("hsl") { return parseFunction(text) }
        if text.hasPrefix("var(") || text.hasPrefix("color(") { return .unknown }
        if let hex = named[text] { return parseHex(hex) }
        return nil
    }

    private static func parseHex(_ digits: String) -> ParsedColor {
        var hex = digits
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return .unknown }
        if hex.count == 8 { return paint(color(value >> 8), alpha: Double(value & 0xFF) / 255) }
        return .solid(color(value))
    }

    private static func color(_ value: UInt64) -> RGBColor {
        RGBColor(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    private static func paint(_ color: RGBColor, alpha: Double) -> ParsedColor {
        alpha >= 1 ? .solid(color) : alpha <= 0 ? .inherit : .translucent(color, alpha)
    }

    private static func parseFunction(_ text: String) -> ParsedColor {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return .unknown }
        let inner = text[text.index(after: open)..<close]
        let parts = inner.split(whereSeparator: { ", /".contains($0) }).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return .unknown }
        var alpha = 1.0
        if parts.count == 4 { alpha = percentOrNumber(parts[3]) ?? 1 }
        if text.hasPrefix("hsl") { return parseHSL(parts, alpha: alpha) }
        var channels: [Double] = []
        for part in parts.prefix(3) {
            if part.hasSuffix("%"), let value = Double(part.dropLast()) {
                channels.append(min(max(value / 100, 0), 1))
            } else if let value = Double(part) {
                channels.append(min(max(value / 255, 0), 1))
            } else {
                return .unknown
            }
        }
        return paint(RGBColor(red: channels[0], green: channels[1], blue: channels[2]), alpha: alpha)
    }

    private static func percentOrNumber(_ part: String) -> Double? {
        part.hasSuffix("%") ? Double(part.dropLast()).map { $0 / 100 } : Double(part)
    }

    private static func parseHSL(_ parts: [String], alpha: Double) -> ParsedColor {
        let hueText = parts[0].replacingOccurrences(of: "deg", with: "")
        guard let hue = Double(hueText), let saturation = percentOrNumber(parts[1]), let lightness = percentOrNumber(parts[2]) else {
            return .unknown
        }
        let normalised = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return paint(RGBColor.fromHSL(hue: normalised, saturation: min(max(saturation, 0), 1), lightness: min(max(lightness, 0), 1)), alpha: alpha)
    }
}

/// How one start tag looks to the repair.
private struct TagFacts {
    var background: ParsedColor?
    var textColor: ParsedColor?
    var isHidden = false
    var isLargeText = false
}

private struct StackEntry {
    var name: String
    var background: RGBColor?
    var color: RGBColor
}

/// What the message set for itself; read by the theme choice.
struct DesignSignals: Equatable {
    var lightBackgrounds = 0
    var explicitColours = 0
    var styleSheetColours = false

    /// Heavily designed: a branded light layout or lots of explicit colour.
    var isHeavilyDesigned: Bool { lightBackgrounds > 0 || styleSheetColours || explicitColours >= 10 }
}

/// Makes the message's own text colours readable on the background they end up on. JavaScript is off in the message
/// view, so this is a single static pass over the HTML: it tracks the effective background of each start tag the way
/// the cascade would for inline styles and legacy attributes, and rewrites any text colour whose WCAG contrast is below
/// 4.5 (3 for large or bold text), keeping the hue and moving the lightness. Rules in a style sheet are not rewritten here;
/// the runtime pass (MessageContrastScript) covers them once the real cascade is known.
enum ContrastRepair {
    static let elementCap = 5000
    private static let voidTags: Set<String> = [
        "br", "img", "hr", "input", "meta", "link", "col", "area", "base", "wbr", "source", "track", "embed", "param",
    ]
    private static let boldTags: Set<String> = ["b", "strong", "th", "h1", "h2", "h3", "h4", "h5", "h6"]
    private static let lightSurfaceTags: Set<String> = ["table", "tr", "td", "th", "div", "center", "body"]
    private static let tagPattern = try? NSRegularExpression(pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:"[^"]*"|'[^']*'|[^>"'])*)>"#)

    /// - Parameters:
    ///   - pageBackground: what shows behind the message where it sets no background.
    ///   - pageText: the text colour of the message where it sets none.
    static func repair(_ html: String, pageBackground: RGBColor, pageText: RGBColor) -> (html: String, signals: DesignSignals) {
        guard let tagPattern else { return (html, DesignSignals()) }
        var signals = DesignSignals()
        signals.styleSheetColours = styleSheetSetsColours(html)
        var stack = [StackEntry(name: "", background: pageBackground, color: pageText)]
        var output = ""
        var cursor = html.startIndex
        var processed = 0
        for match in tagPattern.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard processed < elementCap, let range = Range(match.range, in: html),
                  let closing = Range(match.range(at: 1), in: html), let nameRange = Range(match.range(at: 2), in: html) else { break }
            output += html[cursor..<range.lowerBound]
            cursor = range.upperBound
            let tag = String(html[range])
            let name = html[nameRange].lowercased()
            if !html[closing].isEmpty {
                popStack(&stack, to: name)
                output += tag
            } else if voidTags.contains(name) || tag.hasSuffix("/>") {
                output += tag
            } else {
                processed += 1
                output += open(tag, name: name, stack: &stack, signals: &signals)
            }
        }
        output += html[cursor...]
        return (output, signals)
    }

    private static func popStack(_ stack: inout [StackEntry], to name: String) {
        guard let index = stack.lastIndex(where: { $0.name == name }), index > 0 else { return }
        stack.removeSubrange(index...)
    }

    private static func open(_ tag: String, name: String, stack: inout [StackEntry], signals: inout DesignSignals) -> String {
        let parent = stack[stack.count - 1]
        // Most tags carry no colour at all: skip the attribute reads for them.
        let lowered = tag.lowercased()
        guard lowered.contains("color") || lowered.contains("background") else {
            stack.append(StackEntry(name: name, background: parent.background, color: parent.color))
            return tag
        }
        let facts = readFacts(tag, name: name)
        var background = parent.background
        switch facts.background {
        case .solid(let paint)?:
            background = paint
            if paint.luminance > 0.5, lightSurfaceTags.contains(name) { signals.lightBackgrounds += 1 }
        case .translucent(let paint, let alpha)?:
            background = parent.background.map { paint.blended(alpha: alpha, over: $0) }
        case .unknown?: background = nil
        default: break
        }
        var color = parent.color
        var result = tag
        var textIsKnown = true
        switch facts.textColor {
        case .solid(let own)?:
            color = own
            signals.explicitColours += 1
        case .translucent(let own, let alpha)?:
            signals.explicitColours += 1
            if let background { color = own.blended(alpha: alpha, over: background) } else { textIsKnown = false }
        case .unknown?: textIsKnown = false
        default: break
        }
        let hasOwnBackground = facts.background != nil && facts.background != .inherit
        let setsColour = facts.textColor != nil && facts.textColor != .inherit
        if !facts.isHidden, textIsKnown, let background, setsColour || hasOwnBackground {
            let required = facts.isLargeText ? 3.0 : 4.5
            if RGBColor.contrast(color, background) < required {
                // Repair aims higher than the threshold so the text reads comfortably, not just barely.
                color = adjusted(color, on: background, required: facts.isLargeText ? 4.5 : 7)
                result = settingColor(color, in: tag, name: name)
            }
        }
        stack.append(StackEntry(name: name, background: background, color: color))
        return result
    }

    /// The colour's own hue with the lightness moved, as little as possible, until the contrast passes.
    static func adjusted(_ color: RGBColor, on background: RGBColor, required: Double) -> RGBColor {
        let white = RGBColor(red: 1, green: 1, blue: 1)
        let black = RGBColor(red: 0, green: 0, blue: 0)
        let towardWhite = RGBColor.contrast(white, background) >= RGBColor.contrast(black, background)
        let extreme: Double = towardWhite ? 1 : 0
        // A little above the threshold so that rounding to 8-bit channels cannot drop it back under.
        let target = required + 0.1
        guard RGBColor.contrast(color.withLightness(extreme), background) >= target else { return towardWhite ? white : black }
        var passing = extreme
        var failing = color.lightness
        for _ in 0..<20 {
            let middle = (passing + failing) / 2
            if RGBColor.contrast(color.withLightness(middle), background) >= target { passing = middle } else { failing = middle }
        }
        return color.withLightness(passing)
    }

    private static func readFacts(_ tag: String, name: String) -> TagFacts {
        var facts = TagFacts()
        let style = HTMLAttributes.value(of: "style", in: tag).map(HTMLAttributes.decodeEntities) ?? ""
        let declarations = StyleDeclarations(style)
        if let value = declarations["background-color"] {
            facts.background = CSSColorParser.parse(value) ?? .unknown
        } else if let shorthand = declarations["background"] {
            facts.background = backgroundColorToken(shorthand).flatMap(CSSColorParser.parse) ?? .unknown
        } else if let attribute = HTMLAttributes.value(of: "bgcolor", in: tag) {
            facts.background = CSSColorParser.parse(attribute) ?? .unknown
        }
        if HTMLAttributes.value(of: "background", in: tag) != nil || declarations["background-image"].map({ $0 != "none" }) == true {
            facts.background = .unknown
        }
        if let value = declarations["color"] {
            facts.textColor = CSSColorParser.parse(value) ?? .unknown
        } else if name == "font", let attribute = HTMLAttributes.value(of: "color", in: tag) {
            facts.textColor = CSSColorParser.parse(attribute) ?? .unknown
        }
        let hiddenByStyle = declarations["display"] == "none" || declarations["visibility"] == "hidden"
        facts.isHidden = hiddenByStyle || tag.range(of: #"\shidden[\s>/=]"#, options: [.regularExpression, .caseInsensitive]) != nil
        facts.isLargeText = isLarge(declarations, name: name)
        return facts
    }

    /// The colour token of a background shorthand; nil when it paints an image or gradient.
    private static func backgroundColorToken(_ shorthand: String) -> String? {
        if shorthand.contains("url(") || shorthand.contains("gradient") { return nil }
        let tokens = shorthand.split(separator: " ").map(String.init)
        return tokens.first { CSSColorParser.parse($0) != nil } ?? "transparent"
    }

    private static func isLarge(_ declarations: StyleDeclarations, name: String) -> Bool {
        let weight = declarations["font-weight"] ?? ""
        let isBold = boldTags.contains(name) || weight == "bold" || weight == "bolder" || (Int(weight) ?? 0) >= 600
        guard let size = declarations["font-size"], let pixelSize = pixels(size) else { return false }
        return pixelSize >= 24 || (isBold && pixelSize >= 18.66)
    }

    private static func pixels(_ value: String) -> Double? {
        if value.hasSuffix("px") { return Double(value.dropLast(2)) }
        if value.hasSuffix("pt") { return Double(value.dropLast(2)).map { $0 * 4 / 3 } }
        return nil
    }

    /// Sets the repaired colour inline with !important, so that a style sheet rule (even an important one) cannot win.
    private static func settingColor(_ color: RGBColor, in tag: String, name: String) -> String {
        var result = tag
        if name == "font", HTMLAttributes.value(of: "color", in: result) != nil {
            result = HTMLAttributes.setting("color", to: color.hex, in: result)
        }
        var kept: [String] = []
        if let style = HTMLAttributes.value(of: "style", in: result) {
            kept = HTMLAttributes.decodeEntities(style).split(separator: ";").map(String.init).filter { declaration in
                guard let colon = declaration.firstIndex(of: ":") else { return true }
                return declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased() != "color"
            }
        }
        kept.append("color:\(color.hex) !important")
        return HTMLAttributes.setting("style", to: kept.joined(separator: ";"), in: result)
    }

    private static func styleSheetSetsColours(_ html: String) -> Bool {
        guard let blocks = try? NSRegularExpression(pattern: "<style\\b[^>]*>(.*?)</style\\s*>", options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return false }
        for match in blocks.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let sheet = html[range].lowercased()
            if sheet.contains("color:") || sheet.contains("background:") || sheet.contains("background-color:") { return true }
        }
        return false
    }
}

/// The declarations of an inline style attribute, lowercased, the last one of a name winning.
private struct StyleDeclarations {
    private var values: [String: String] = [:]

    init(_ style: String) {
        for declaration in style.split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let name = declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            var value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            if let important = value.range(of: "!important") { value.removeSubrange(important) }
            values[name] = value.trimmingCharacters(in: .whitespaces)
        }
    }

    subscript(name: String) -> String? { values[name] }
}
