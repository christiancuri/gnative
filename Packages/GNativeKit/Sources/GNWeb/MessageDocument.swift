import Foundation

/// Colours and mode the message document is drawn with. Hex strings (`#RRGGBB`) so GNWeb does not depend on the
/// design package; the app passes the GNDesign tokens.
public struct MessageAppearance: Sendable, Hashable {
    public var isDark: Bool
    /// "Use dark backgrounds for messages": in dark mode the body follows the dark theme; off keeps a light "paper".
    public var darkBackgrounds: Bool
    public var textHex: String
    public var secondaryTextHex: String
    public var linkHex: String
    public var ruleHex: String
    public var codeBackgroundHex: String
    public var fontSize: Int

    public init(
        isDark: Bool, darkBackgrounds: Bool = true, textHex: String, secondaryTextHex: String, linkHex: String,
        ruleHex: String, codeBackgroundHex: String, fontSize: Int = 14
    ) {
        self.isDark = isDark
        self.darkBackgrounds = darkBackgrounds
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

    public init(html: String, report: RemoteContentReport) {
        self.html = html
        self.report = report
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
        var body = html.map(HTMLCleaner.clean) ?? HTMLCleaner.plainTextToHTML(plainText)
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
        let styled = MessageStyle.css(for: appearance, ownColours: html.map(RemoteContentScanner.hasOwnColours) ?? false)
        let document = """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">\
        <meta name="color-scheme" content="\(appearance.isDark ? "dark" : "light")"><style>\(styled)</style></head>\
        <body><div class="gn-body">\(body)</div></body></html>
        """
        return MessageDocument(html: document, report: report)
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

    /// Does the message set its own colours (so a dark theme needs help)?
    static func hasOwnColours(_ html: String) -> Bool {
        let lower = html.lowercased()
        return ["bgcolor", "background", "color:", "color=", "<font"].contains { lower.contains($0) }
    }
}

enum MessageStyle {
    static func css(for appearance: MessageAppearance, ownColours: Bool) -> String {
        let paper = appearance.isDark && !appearance.darkBackgrounds
        let dark = appearance.isDark && appearance.darkBackgrounds
        let text = paper ? "#1d1d1f" : appearance.textHex
        let secondary = paper ? "#6e6e73" : appearance.secondaryTextHex
        let link = paper ? "#0a64d6" : appearance.linkHex
        let rule = paper ? "#d2d2d7" : appearance.ruleHex
        let code = paper ? "#f2f2f4" : appearance.codeBackgroundHex
        // Mail that sets its own colours (white background, black text) gets a soft inversion in the dark theme;
        // images are inverted back. Mail without colours just follows the theme.
        let invert = dark && ownColours
        return """
        :root { color-scheme: \(paper ? "light" : appearance.isDark ? "dark" : "light"); }
        html { background: \(paper ? "#ffffff" : "transparent"); }
        body { margin: 0; padding: 0; background: transparent; color: \(text); \
        font: \(appearance.fontSize)px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; \
        -webkit-font-smoothing: antialiased; overflow-wrap: anywhere; }
        .gn-body { display: flow-root; \(paper ? "background: #ffffff; padding: 12px 14px; border-radius: 8px;" : "") \
        \(invert ? "filter: invert(0.92) hue-rotate(180deg);" : "") }
        .gn-body img, .gn-body video { max-width: 100%; height: auto; \(invert ? "filter: invert(1) hue-rotate(180deg);" : "") }
        .gn-body table { max-width: 100%; }
        a { color: \(link); text-decoration: none; } a:hover { text-decoration: underline; }
        blockquote { margin: 8px 0; padding: 0 0 0 12px; border-left: 2px solid \(rule); color: \(secondary); }
        pre, code { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 12.5px; background: \(code); border-radius: 4px; }
        pre { padding: 8px 10px; overflow-x: auto; } code { padding: 1px 4px; }
        hr { border: 0; border-top: 1px solid \(rule); }
        """
    }
}
