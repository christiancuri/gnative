import Foundation
@testable import GNMime
import Testing

@Suite("GNMime HTML")
struct HTMLTests {
    @Test func escaping() {
        #expect(HTMLText.escapeText("a < b & c > d \"q\"") == "a &lt; b &amp; c &gt; d \"q\"")
        #expect(HTMLText.escapeAttribute("a\"b'c<d>&") == "a&quot;b&#39;c&lt;d&gt;&amp;")
    }

    @Test func plainTextBecomesHTMLLines() {
        #expect(HTMLText.plainTextToHTML("a & b\r\nc <d>\n\ne") == "a &amp; b<br>c &lt;d&gt;<br><br>e")
        #expect(HTMLText.plainTextToHTML("") == "")
    }

    @Test func entitiesNamedNumericAndUnknown() {
        #expect(HTMLText.decodeEntities("Caf&eacute; &amp; &#233; &#xE9; &euro; &nbsp;x") == "Café & é é € \u{a0}x")
        #expect(HTMLText.decodeEntities("&unknown; &amp") == "&unknown; &amp")
        #expect(HTMLText.decodeEntities("a & b") == "a & b")
        #expect(HTMLText.decodeEntities("&#0; &#xD800; &#99999999;") == "\u{FFFD} \u{FFFD} \u{FFFD}")
        #expect(HTMLText.decodeEntities("&lt;tag&gt;") == "<tag>")
    }

    @Test func latin1EntityTableIsAligned() {
        #expect(HTMLText.namedEntity("nbsp") == "\u{A0}")
        #expect(HTMLText.namedEntity("copy") == "©")
        #expect(HTMLText.namedEntity("Agrave") == "À")
        #expect(HTMLText.namedEntity("eacute") == "é")
        #expect(HTMLText.namedEntity("yuml") == "ÿ")
        #expect(HTMLText.namedEntity("divide") == "÷")
        #expect(HTMLText.namedEntity("szlig") == "ß")
    }

    @Test func scannerTokenizesTagsTextAndComments() throws {
        let tokens = HTMLText.scan("a<b class=\"x>y\">t</b><!-- c --><br/>& < 3")
        guard case let .text(first) = tokens[0], first == "a" else { Issue.record("token 0"); return }
        guard case let .open(name, attributes, _, _) = tokens[1], name == "b", attributes.contains("x>y") else { Issue.record("token 1"); return }
        guard case let .text(second) = tokens[2], second == "t" else { Issue.record("token 2"); return }
        guard case let .close(closed) = tokens[3], closed == "b" else { Issue.record("token 3"); return }
        guard case .ignored = tokens[4] else { Issue.record("token 4"); return }
        guard case let .open(brName, _, selfClosing, _) = tokens[5], brName == "br", selfClosing else { Issue.record("token 5"); return }
        let rest = tokens[6...].compactMap { token -> String? in
            if case let .text(text) = token { return text }
            return nil
        }.joined()
        #expect(rest == "& < 3")
    }

    @Test func scannerTreatsScriptAndStyleAsRawText() {
        let tokens = HTMLText.scan("<script>if (a<b) {}</script>x")
        guard case let .text(body) = tokens[1], body == "if (a<b) {}" else { Issue.record("script body"); return }
        guard case let .close(name) = tokens[2], name == "script" else { Issue.record("script close"); return }
    }

    @Test func scannerSurvivesTruncatedInput() {
        for input in ["<", "<a", "<a href=\"x", "<!--", "<!-- x", "</", "</a", "<script>x", "<<<>>>"] {
            _ = HTMLText.scan(input).count
        }
    }

    @Test func linksComeInDocumentOrderWithoutRepeats() {
        let html = "<aside>x</aside><a class=\"b\" HREF='https://a.example/x?y=1&amp;z=2'>go</a>"
            + "<A href=\"mailto:a@example.com\">m</A><a href=\"https://a.example/x?y=1&z=2\">again</a>"
            + "<a href=\"http://b.example/\">b</a><a>none</a>"
        #expect(HTMLText.links(html) == ["https://a.example/x?y=1&z=2", "http://b.example/"])
    }

    @Test func attributesAreFoundCaseInsensitively() {
        #expect(HTMLText.attribute(" HREF=\"a&amp;b\" class='x y'", "href") == "a&b")
        #expect(HTMLText.attribute(" HREF=\"a\" class='x y'", "class") == "x y")
        #expect(HTMLText.attribute(" data-x=1 id=main", "id") == "main")
        #expect(HTMLText.attribute(" disabled ", "disabled") == "")
        #expect(HTMLText.attribute(" a=b", "c") == nil)
    }

    @Test func textFromSimpleHTML() {
        #expect(HTMLText.toText("<div>Hello<br>World</div>") == "Hello\nWorld")
        #expect(HTMLText.toText("<p>One</p><p>Two</p>") == "One\n\nTwo")
        #expect(HTMLText.toText("<div>a</div><div>b</div>") == "a\nb")
        #expect(HTMLText.toText("Caf&eacute; &amp; cr&egrave;me") == "Café & crème")
    }

    @Test func whitespaceCollapsesOutsidePre() {
        #expect(HTMLText.toText("<div>a   b\n\n  c</div>") == "a b c")
        #expect(HTMLText.toText("<b>foo</b> <i>bar</i>") == "foo bar")
        #expect(HTMLText.toText("<pre>a  b\n  c</pre>") == "a  b\n  c")
    }

    @Test func hiddenElementsAreDropped() {
        #expect(HTMLText.toText("<head><title>T</title><style>p{}</style></head><body>Hi<script>x()</script></body>") == "Hi")
    }

    @Test func listsLinksAndImages() {
        #expect(HTMLText.toText("<ul><li>one</li><li>two</li></ul>") == "* one\n* two")
        #expect(HTMLText.toText("<a href=\"https://example.com/x\">our site</a>") == "our site <https://example.com/x>")
        #expect(HTMLText.toText("<a href=\"https://example.com\">https://example.com</a>") == "https://example.com")
        #expect(HTMLText.toText("<a href=\"mailto:a@example.com\">a@example.com</a>") == "a@example.com")
        #expect(HTMLText.toText("<a href=\"javascript:x()\">click</a>") == "click")
        #expect(HTMLText.toText("a<img src=x alt=\"Logo\">b") == "a[image: Logo]b")
    }

    @Test func blockquotesArePrefixedWithMarkers() {
        #expect(
            HTMLText.toText("<div>reply</div><blockquote>quoted<br>more<blockquote>deeper</blockquote></blockquote>")
                == "reply\n\n> quoted\n> more\n>\n> > deeper"
        )
    }

    @Test func signatureDelimiterKeepsItsTrailingSpace() {
        #expect(HTMLText.toText("<div>Hi</div><span class=\"gmail_signature_prefix\">-- </span><br><div>Ana</div>") == "Hi\n-- \nAna")
        #expect(HTMLText.toText("a<br>--<br>b") == "a\n-- \nb")
        // Only the whole line "--" counts.
        #expect(HTMLText.toText("a<br>-- b<br>c") == "a\n-- b\nc")
    }

    @Test func explicitBlankLines() {
        #expect(HTMLText.toText("a<br><br>b") == "a\n\nb")
        #expect(HTMLText.toText("<div>a</div><div><br></div><div>b</div>") == "a\n\nb")
    }

    @Test func hostileNestingStaysCheap() {
        let start = ContinuousClock.now
        let html = String(repeating: "<blockquote>", count: 50_000) + "deep" + String(repeating: "</blockquote>", count: 50_000)
        #expect(HTMLText.toText(html) == String(repeating: "> ", count: HTMLText.maxQuoteMarkers) + "deep")
        let divs = String(repeating: "<div>", count: 100_000) + "x" + String(repeating: "</div>", count: 100_000)
        #expect(HTMLText.toText(divs) == "x")
        _ = HTMLText.toText(String(repeating: "<a href=\"https://x.example\">", count: 50_000))
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func visibleTextIgnoresMarkupAndBlanks() {
        #expect(HTMLText.visibleText("<div> <br> &nbsp; </div>") == "")
        #expect(HTMLText.visibleText("<div>Hello <b>big</b>   world</div><script>x</script>") == "Hello big world")
        #expect(HTMLText.visibleText("<style>p{}</style>") == "")
    }

    @Test func cidReferencesAreCollectedNormalized() {
        let html = "<img src=\"cid:Logo@Example\"><img src='CID:b%40c'><div style=\"background:url(cid:bg1)\"></div>"
            + "<img src=\"cid:Logo@Example\"><a href=\"https://x.y/cid:no\">z</a>"
        let found = HTMLText.cidReferences(html)
        #expect(found.contains("logo@example"))
        #expect(found.contains("b@c"))
        #expect(found.contains("bg1"))
        // No duplicates.
        #expect(found.filter { $0 == "logo@example" }.count == 1)
    }
}
