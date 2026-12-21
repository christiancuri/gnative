import Foundation
import GNCore

/// Colours and mode the message document is drawn with. Hex strings (`#RRGGBB`) so GNWeb does not depend on the
/// design package; the app passes the GNDesign tokens.
public struct MessageAppearance: Sendable, Hashable {
    public var isDark: Bool
    /// "Message appearance in Dark Mode": automatic picks the dark theme or a light "paper" card per message.
    public var darkMode: MessageDarkMode
    /// The colour behind the message in the app (where the message sets no background); defaults per theme.
    public var backgroundHex: String?
    public var textHex: String
    public var secondaryTextHex: String
    public var linkHex: String
    public var ruleHex: String
    public var codeBackgroundHex: String
    public var fontSize: Int

    public init(
        isDark: Bool, darkMode: MessageDarkMode = .automatic, backgroundHex: String? = nil, textHex: String, secondaryTextHex: String,
        linkHex: String, ruleHex: String, codeBackgroundHex: String, fontSize: Int = 14
    ) {
        self.isDark = isDark
        self.darkMode = darkMode
        self.backgroundHex = backgroundHex
        self.textHex = textHex
        self.secondaryTextHex = secondaryTextHex
        self.linkHex = linkHex
        self.ruleHex = ruleHex
        self.codeBackgroundHex = codeBackgroundHex
        self.fontSize = fontSize
    }
}

/// What the document could not load, for the banner above the body.
public struct RemoteContentReport: Sendable, Equatable {
    /// Remote images that "Load images" would show (trackers excluded).
    public var remoteImageCount: Int
    /// Hosts of the trackers that were blocked (known addresses and declared pixels), without repeats.
    public var blockedTrackers: [String]

    public init(remoteImageCount: Int = 0, blockedTrackers: [String] = []) {
        self.remoteImageCount = remoteImageCount
        self.blockedTrackers = blockedTrackers
    }

    public var hasBlockedImages: Bool { remoteImageCount > 0 }
    public var isEmpty: Bool { remoteImageCount == 0 && blockedTrackers.isEmpty }
}

/// The HTML document of one message, ready for the web view: clean-up, `cid:` rewrite, tracker neutralising and the
/// theme. The security headers are added by the scheme handler.
public struct MessageDocument: Sendable, Equatable {
    public var html: String
    public var report: RemoteContentReport
    /// The message is drawn on a light paper card in the dark theme (the reader offers "View in Dark").
    public var usesPaper: Bool

    public init(html: String, report: RemoteContentReport, usesPaper: Bool = false) {
        self.html = html
        self.report = report
        self.usesPaper = usesPaper
    }

    /// - Parameters:
    ///   - html: HTML body, or `nil` to draw `plainText`.
    ///   - inlineContentIDs: Content-IDs of the inline parts the scheme handler can serve.
    public static func build(
        html: String?,
        plainText: String,
        inlineContentIDs: Set<String> = [],
        generation: Int,
        index: Int,
        appearance: MessageAppearance,
        preventTracking: Bool = true
    ) -> MessageDocument {
        var body = html.map { HTMLCleaner.clean(BodyHoist.hoist($0)) } ?? HTMLCleaner.plainTextToHTML(plainText)
        body = CidRewriter.rewrite(body) { id in
            inlineContentIDs.contains(id) ? GNScheme.cidURL(generation: generation, index: index, contentID: id) : nil
        }
        var report = RemoteContentScanner.scan(body)
        if preventTracking {
            body = TrackerList.neutralize(body).html
        } else {
            // Not hiding trackers: they count as ordinary remote images.
            report.remoteImageCount += report.blockedTrackers.count
            report.blockedTrackers = []
        }
        let theme = html == nil ? MessageTheme(appearance: appearance) : MessageTheme.choose(&body, appearance: appearance)
        let styled = MessageStyle.css(for: appearance, paper: theme.paper)
        let document = """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">\
        <meta name="color-scheme" content="\(appearance.isDark ? "dark" : "light")"><style>\(styled)</style></head>\
        <body><div class="gn-body">\(body)</div></body></html>
        """
        return MessageDocument(html: document, report: report, usesPaper: theme.paper)
    }
}

/// Defensive clean-up of mail HTML. The CSP and JavaScript-off are the real defences; this removes what has no
/// reason to be in a mail view.
enum HTMLCleaner {
    private static func make(_ pattern: String) -> NSRegularExpression {
        // Literal patterns of this file; a failure is a programming error caught by the tests.
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static let blockTags = ["script", "iframe", "object", "frame", "frameset", "noscript", "title", "applet"]
    private static let blocks = blockTags.map { make("<\($0)\\b[^>]*>.*?</\($0)\\s*>") }
    private static let singles = make("</?(?:base|link|meta|embed|form|input|button|textarea|select|html|head|body)\\b[^>]*>|<!doctype[^>]*>|<!--.*?-->")
    private static let handlers = make(#"\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#)
    private static let scriptURLs = make(
        #"(href|src|action|formaction|xlink:href)\s*=\s*(?:"\s*(?:javascript|vbscript):[^"]*"|'\s*(?:javascript|vbscript):[^']*')"#
    )

    static func clean(_ html: String) -> String {
        var text = html
        for expression in blocks {
            text = expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        text = singles.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        text = handlers.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        text = scriptURLs.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1=\"#\"")
        return text
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Plain text as HTML: escaped, links made clickable, line breaks kept.
    static func plainTextToHTML(_ text: String) -> String {
        let escaped = escape(text)
        let linked = linkPattern.stringByReplacingMatches(
            in: escaped, range: NSRange(escaped.startIndex..., in: escaped), withTemplate: "<a href=\"$0\">$0</a>"
        )
        return "<div style=\"white-space: pre-wrap\">\(linked)</div>"
    }

    private static let linkPattern = make(#"https?://[^\s<>"]+[^\s<>".,;:!?)]"#)
}

/// What the HTML would load from the network.
enum RemoteContentScanner {
    private static let imageTag = try? NSRegularExpression(pattern: "<img(?=[\\s/>])[^>]*>", options: [.caseInsensitive])
    private static let cssURL = try? NSRegularExpression(pattern: #"url\(\s*["']?((?:https?:)?//[^)"'\s]+)"#, options: [.caseInsensitive])

    static func scan(_ html: String) -> RemoteContentReport {
        var urls: [(url: String, tiny: Bool)] = []
        if let imageTag {
            for match in imageTag.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let range = Range(match.range, in: html) else { continue }
                let tag = String(html[range])
                if let source = HTMLAttributes.value(of: "src", in: tag), TrackerList.isRemote(source) {
                    urls.append((source, TrackerList.declaresTinySize(tag)))
                }
            }
        }
        if let cssURL {
            for match in cssURL.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                if let range = Range(match.range(at: 1), in: html) { urls.append((String(html[range]), false)) }
            }
        }
        var trackers: [String] = []
        var images = 0
        for entry in urls {
            let decoded = HTMLAttributes.decodeEntities(entry.url)
            if TrackerList.isTracker(decoded) || entry.tiny {
                let host = TrackerList.remoteParts(decoded)?.host ?? decoded
                if !trackers.contains(host) { trackers.append(host) }
            } else {
                images += 1
            }
        }
        return RemoteContentReport(remoteImageCount: images, blockedTrackers: trackers)
    }

}

/// Moves the colours of the body tag (bgcolor, text, style) to a div, because the clean-up drops the body tag.
enum BodyHoist {
    private static let closing = try? NSRegularExpression(pattern: #"</body\s*>"#, options: [.caseInsensitive])

    static func hoist(_ html: String) -> String {
        var hoisted = false
        let result = HTMLAttributes.replaceTags(named: "body", in: html) { tag in
            var declarations: [String] = []
            if let style = HTMLAttributes.value(of: "style", in: tag) { declarations.append(style) }
            if let background = HTMLAttributes.value(of: "bgcolor", in: tag) { declarations.append("background-color:\(background)") }
            if let text = HTMLAttributes.value(of: "text", in: tag) { declarations.append("color:\(text)") }
            guard !declarations.isEmpty else { return nil }
            hoisted = true
            let style = declarations.joined(separator: ";").replacingOccurrences(of: "\"", with: "&quot;")
            return "<div style=\"\(style)\">"
        }
        guard hoisted, let closing else { return result }
        return closing.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: "</div>")
    }
}

/// How one message is drawn in the current theme.
struct MessageTheme {
    /// A light card at normal brightness instead of the app's dark background.
    var paper: Bool

    init(appearance: MessageAppearance) {
        paper = appearance.isDark && appearance.darkMode == .alwaysLight
    }

    static let paperText = "#1d1d1f"

    /// Repairs the contrast of `body` for the theme it ends up on and decides that theme.
    static func choose(_ body: inout String, appearance: MessageAppearance) -> MessageTheme {
        let fallbackBackground = appearance.isDark ? "#16181D" : "#FFFFFF"
        let pageText = color(appearance.textHex)
        let theme = MessageTheme(appearance: appearance)
        if theme.paper {
            body = ContrastRepair.repair(body, pageBackground: color("#FFFFFF"), pageText: color(paperText)).html
        } else {
            let page = color(appearance.backgroundHex ?? fallbackBackground)
            if appearance.isDark { body = DarkAdaptation.adapt(body, pageBackground: page) }
            body = ContrastRepair.repair(body, pageBackground: page, pageText: pageText).html
        }
        return theme
    }

    private static func color(_ hex: String) -> RGBColor {
        if case .solid(let value)? = CSSColorParser.parse(hex) { return value }
        return RGBColor(red: 0, green: 0, blue: 0)
    }
}

enum MessageStyle {
    static func css(for appearance: MessageAppearance, paper: Bool) -> String {
        let text = paper ? MessageTheme.paperText : appearance.textHex
        let secondary = paper ? "#6e6e73" : appearance.secondaryTextHex
        let link = paper ? "#0a64d6" : appearance.linkHex
        let rule = paper ? "#d2d2d7" : appearance.ruleHex
        let code = paper ? "#f2f2f4" : appearance.codeBackgroundHex
        // No filter or overlay: a message is drawn at normal brightness, on the dark theme or on a light paper card.
        let page = paper ? "#ffffff" : appearance.backgroundHex ?? (appearance.isDark ? "#16181D" : "#FFFFFF")
        return """
        :root { color-scheme: \(paper ? "light" : appearance.isDark ? "dark" : "light"); --gn-page-bg: \(page); }
        html { background: \(paper ? "#ffffff" : "transparent"); }
        body { margin: 0; padding: 0; background: transparent; color: \(text); \
        font: \(appearance.fontSize)px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; \
        -webkit-font-smoothing: antialiased; overflow-wrap: break-word; }
        .gn-body { display: flow-root; \(paper ? "background: #ffffff; padding: 12px 14px; border-radius: 8px;" : "") }
        .gn-body img, .gn-body video { max-width: 100%; height: auto; }
        .gn-body table { max-width: 100%; }
        .gn-body td, .gn-body th { overflow-wrap: normal; word-break: normal; }
        .gn-body td img, .gn-body th img { max-width: none; }
        a { color: \(link); text-decoration: none; } a:hover { text-decoration: underline; }
        blockquote { margin: 8px 0; padding: 0 0 0 12px; border-left: 2px solid \(rule); color: \(secondary); }
        pre, code { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 12.5px; background: \(code); border-radius: 4px; }
        pre { padding: 8px 10px; overflow-x: auto; } code { padding: 1px 4px; }
        hr { border: 0; border-top: 1px solid \(rule); }
        """
    }
}
