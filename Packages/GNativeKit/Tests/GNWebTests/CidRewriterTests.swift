import Foundation
@testable import GNWeb
import Testing

@Suite("cid: rewrite")
struct CidRewriterTests {
    private func rewrite(_ html: String, known: Set<String> = ["logo", "a b"]) -> String {
        CidRewriter.rewrite(html) { known.contains($0) ? "x-gn://app/c/\($0.replacingOccurrences(of: " ", with: "%20"))" : nil }
    }

    @Test func rewritesSrcBackgroundPosterAndSrcset() {
        #expect(rewrite("<img src=\"cid:logo\">") == "<img src=\"x-gn://app/c/logo\">")
        #expect(rewrite("<td background='cid:logo'>") == "<td background='x-gn://app/c/logo'>")
        #expect(rewrite("<video poster=\"CID:logo\">") == "<video poster=\"x-gn://app/c/logo\">")
        #expect(rewrite("<img srcset=\"cid:logo 1x, https://x.example/b.png 2x\">") == "<img srcset=\"x-gn://app/c/logo 1x, https://x.example/b.png 2x\">")
    }

    @Test func rewritesCSSURLsInStyleAttributesAndBlocks() {
        #expect(rewrite("<div style=\"background:url('cid:logo') no-repeat\">") == "<div style=\"background:url(x-gn://app/c/logo) no-repeat\">")
        #expect(rewrite("<style>.a{background:url(cid:logo)}</style>") == "<style>.a{background:url(x-gn://app/c/logo)}</style>")
    }

    @Test func decodesEntitiesAndPercentEscapesInTheContentID() {
        #expect(rewrite("<img src=\"cid:a%20b\">") == "<img src=\"x-gn://app/c/a%20b\">")
        #expect(rewrite("<img src=\"cid:&#108;ogo\">") == "<img src=\"x-gn://app/c/logo\">")
    }

    @Test func leavesTextCommentsAndUnknownPartsAlone() {
        #expect(rewrite("<p>see cid:logo in the text</p>") == "<p>see cid:logo in the text</p>")
        #expect(rewrite("<img src=\"cid:missing\">") == "<img src=\"cid:missing\">")
        #expect(rewrite("<img src=\"https://example.com/cid:logo\">") == "<img src=\"https://example.com/cid:logo\">")
    }

    @Test func listsTheReferencedContentIDs() {
        let html = "<img src=\"cid:one\"><img src=\"cid:two\"><div style=\"background:url(cid:one)\"></div>"
        #expect(CidRewriter.referencedContentIDs(in: html) == ["one", "two"])
    }
}
