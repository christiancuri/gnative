import Foundation
@testable import GNMime
import Testing

@Suite("GNMime quoted HTML sanitizer")
struct SanitizerTests {
    private func clean(_ html: String) -> String { QuotedHTMLSanitizer.sanitize(html) }

    @Test func ordinaryEmailHTMLIsKept() {
        let html = "<div dir=\"ltr\">Hi <b>Ana</b>,<br>see <a href=\"https://example.com/x?a=1&amp;b=2\">the link</a> and "
            + "<a href=\"mailto:ana@example.org\">mail me</a>.</div>"
        #expect(clean(html) == html)
    }

    @Test func stylesClassesAndDataAttributesSurvive() {
        let html = "<div class=\"gmail_quote\" data-smartmail=\"gmail_signature\" style=\"color:red;font-weight:bold\">x</div>"
        #expect(clean(html) == html)
    }

    @Test func tablesKeepTheirLayoutAttributes() {
        let html = "<table width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" bgcolor=\"#ffffff\">"
            + "<tbody><tr><td align=\"center\" style=\"padding:0 10px\">x</td></tr></tbody></table>"
        #expect(clean(html) == html)
    }

    @Test func fontTagsAreKept() {
        let html = "<font color=\"#ff0000\" face=\"Arial\" size=\"2\">red</font>"
        #expect(clean(html) == html)
    }

    @Test func documentShellHeadAndScriptsDisappear() {
        let html = "<!DOCTYPE html><html><head><title>t</title><style>p{color:red}</style><meta charset=utf-8></head>"
            + "<body class=\"x\"><!--[if mso]><v:rect/><![endif]--><p>Hello</p><script>evil()</script></body></html>"
        #expect(clean(html) == "<p>Hello</p>")
    }

    @Test func eventHandlersAreRemoved() {
        #expect(clean("<img src=\"https://example.com/a.png\" onerror=\"alert(1)\">") == "<img src=\"https://example.com/a.png\">")
        #expect(clean("<a href=\"https://example.com\" onclick=\"x()\" onmouseover=y()>go</a>") == "<a href=\"https://example.com\">go</a>")
        #expect(clean("<details ontoggle=\"alert(1)\">d</details>") == "<details>d</details>")
    }

    @Test func dangerousURLSchemesAreRemoved() {
        #expect(clean("<a href=\"javascript:alert(1)\">x</a>") == "<a>x</a>")
        #expect(clean("<a href=\" JaVaScRiPt:alert(1)\">x</a>") == "<a>x</a>")
        #expect(clean("<a href=\"vbscript:x\">x</a>") == "<a>x</a>")
        #expect(clean("<a href=\"data:text/html;base64,PHNjcmlwdD4=\">x</a>") == "<a>x</a>")
        #expect(clean("<img src=\"javascript:alert(1)\">") == "<img>")
    }

    @Test func relativeAndProtocolRelativeURLsAreRemoved() {
        #expect(clean("<a href=\"//evil.example/x\">x</a>") == "<a>x</a>")
        #expect(clean("<a href=\"/path\">x</a>") == "<a>x</a>")
        #expect(clean("<img src=\"logo.png\">") == "<img>")
    }

    @Test func cidAndRasterDataImagesAreKept() {
        #expect(clean("<img src=\"cid:logo@example.org\" width=\"10\">") == "<img src=\"cid:logo@example.org\" width=\"10\">")
        let png = "<img src=\"data:image/png;base64,iVBORw0KGgo=\" alt=\"x\">"
        #expect(clean(png) == png)
    }

    @Test func svgDataImagesAndDataInLinksAreRemoved() {
        #expect(clean("<img src=\"data:image/svg+xml;base64,PHN2Zz4=\">") == "<img>")
        #expect(clean("<img src=\"data:text/html,<script>alert(1)</script>\">") == "<img>")
    }

    @Test func activeContentElementsVanishWithTheirContent() {
        let inputs = [
            "<svg onload=\"alert(1)\"><script>alert(1)</script></svg>",
            "<iframe src=\"https://evil.example\">fallback text</iframe>",
            "<object data=\"x.swf\">fallback text</object>",
            "<embed src=\"x.swf\">",
            "<math><mi xlink:href=\"javascript:alert(1)\">x</mi></math>",
            "<style>@import url(https://evil.example/x.css);</style>",
            "<link rel=\"stylesheet\" href=\"https://evil.example/x.css\">",
            "<meta http-equiv=\"refresh\" content=\"0;url=https://evil.example\">",
            "<base href=\"https://evil.example/\">",
            "<template><img src=x onerror=alert(1)></template>",
            "<noscript><img src=x onerror=alert(1)></noscript>",
        ]
        for html in inputs { #expect(clean(html) == "", Comment(rawValue: html)) }
    }

    @Test func embedDoesNotSwallowWhatFollowsIt() {
        #expect(clean("<embed src=\"x.swf\"><p>after</p>") == "<p>after</p>")
    }

    @Test func formsLoseTheirTagsButKeepTheirText() {
        let out = clean("<form action=\"https://evil.example\"><input name=\"x\"><button>Pay</button> now</form>")
        #expect(!out.contains("<form") && !out.contains("<input") && !out.contains("<button"), Comment(rawValue: out))
        #expect(out.contains("Pay"))
    }

    /// No dangerous tag, no on* handler inside a tag, no javascript: URL.
    private func assertNoActiveMarkup(_ out: String, _ input: String) {
        let lower = out.lowercased()
        for piece in lower.split(separator: "<").dropFirst() {
            let tag = piece.split(separator: ">", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            for dangerous in ["script", "iframe", "svg", "object", "embed", "style", "link", "meta", "base", "math", "form"] {
                #expect(!tag.hasPrefix(dangerous), Comment(rawValue: "\(input) -> \(out)"))
            }
            let hasHandler = tag.split(whereSeparator: { $0 == " " }).dropFirst().contains { $0.hasPrefix("on") && $0.contains("=") }
            #expect(!hasHandler, Comment(rawValue: "\(input) -> \(out)"))
        }
        #expect(!lower.contains("href=\"javascript:") && !lower.contains("src=\"javascript:"), Comment(rawValue: "\(input) -> \(out)"))
    }

    @Test func mutationXSSVectorsAreDefused() {
        let inputs = [
            "<scr<script>ipt>alert(1)</scr</script>ipt>",
            "<img src=x onerror=alert(1)//",
            "<noscript><p title=\"</noscript><img src=x onerror=alert(1)>\">",
            "<svg><style><img src=x onerror=alert(1)></style></svg>",
            "<math><mtext><table><mglyph><style><!--</style><img title=\"--&gt;&lt;/mglyph&gt;&lt;img&Tab;src=1&Tab;onerror=alert(1)&gt;\">",
            "<xmp><img src=x onerror=alert(1)></xmp>",
            "<textarea><img src=x onerror=alert(1)></textarea>",
            "<a href=\"&#106;avascript:alert(1)\">x</a>",
            "<a href=\"jav&#x09;ascript:alert(1)\">x</a>",
            "<a href=\"java\nscript:alert(1)\">x</a>",
            "<img src=\"x\" onerror=\"alert(1)\" onload=\"alert(2)\">",
            "<body onload=alert(1)><div onfocus=alert(1) tabindex=0>x</div></body>",
            "<p style=\"background:url(javascript:alert(1))\">x</p>",
            "<iframe srcdoc=\"<script>alert(1)</script>\"></iframe>",
            "<a href=\"https://example.com\" target=\"_blank\" rel=\"opener\">x</a>",
        ]
        for html in inputs {
            let out = clean(html)
            assertNoActiveMarkup(out, html)
            // Parsed again, the result does not change (nothing is left for the parser to reinterpret).
            #expect(clean(out) == out, Comment(rawValue: html))
        }
    }

    @Test func overlayAndResourceStylesAreDropped() {
        #expect(
            clean("<div style=\"position:fixed;top:0;left:0;width:100%;height:100%;z-index:9999;color:red\">x</div>")
                == "<div style=\"width:100%;height:100%;color:red\">x</div>"
        )
        #expect(clean("<div style=\"background:url(https://evil.example/t.png)\">x</div>") == "<div>x</div>")
        #expect(clean("<div style=\"background-image:url(x)\">x</div>") == "<div>x</div>")
        #expect(clean("<div style=\"width:expression(alert(1))\">x</div>") == "<div>x</div>")
        #expect(clean("<div style=\"color:red;behavior:url(x.htc)\">x</div>") == "<div style=\"color:red\">x</div>")
        #expect(clean("<div style=\"c\\6flor:red\">x</div>") == "<div>x</div>")
        #expect(clean("<div style=\"opacity:0;transform:scale(9);filter:blur(1px)\">x</div>") == "<div>x</div>")
        #expect(clean("<p style=\"color:#333;margin:0 0 10px 0;font-family:Arial,sans-serif\">x</p>")
            == "<p style=\"color:#333;margin:0 0 10px 0;font-family:Arial,sans-serif\">x</p>")
    }

    @Test func outputIsBalancedAndIdempotent() {
        let once = clean("<div><b>unclosed <i>tags<div>and <span>spans")
        #expect(once == "<div><b>unclosed <i>tags<div>and <span>spans</span></div></i></b></div>")
        #expect(clean(once) == once)
    }

    @Test func linkAttributesBeyondTheHrefAreDropped() {
        #expect(clean("<a href=\"https://example.com\" target=\"_blank\" rel=\"opener\" download>x</a>") == "<a href=\"https://example.com\">x</a>")
    }

    @Test func textWithSpecialCharactersIsEscaped() {
        #expect(clean("1 < 2 & 3 > 2") == "1 &lt; 2 &amp; 3 &gt; 2")
        #expect(clean("caf&eacute; &amp; cr&egrave;me") == "café &amp; crème")
    }

    @Test func hugeInputIsReducedToTextWithoutParsing() {
        let html = "<p>" + String(repeating: "palavra ", count: 200_000) + "</p>"
        #expect(html.utf8.count > QuotedHTMLSanitizer.maxHTMLBytes)
        let out = clean(html)
        #expect(out.utf8.count <= QuotedHTMLSanitizer.fallbackTextBytes + 16)
        #expect(!out.contains("<p>"))
        #expect(out.hasPrefix("palavra palavra"))
    }

    @Test func emptyAndWhitespaceInput() {
        #expect(clean("") == "")
        #expect(clean("   ") == "")
        #expect(clean("<!-- only a comment -->") == "")
    }
}
