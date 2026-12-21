import Foundation
@testable import GNMime
import Testing

@Suite("GNMime draft text") struct DraftTextTests {
    private let quote = "<div class=\"gmail_quote\"><div class=\"gmail_attr\">On Mon, Bob wrote:<br></div>"
        + "<blockquote class=\"gmail_quote\">Original text</blockquote></div>"

    @Test func aDraftWithOnlyTheQuoteHasNoText() {
        let result = QuoteDetector.draftText(html: "<div><br></div>" + quote)
        #expect(result.text.isEmpty && result.hasQuote)
    }

    @Test func theUsersTextComesWithoutTheQuote() {
        let result = QuoteDetector.draftText(html: "<div>Sounds good</div><br>" + quote)
        #expect(result.text == "Sounds good" && result.hasQuote)
    }

    @Test func withoutAQuoteItIsTheWholeVisibleText() {
        let result = QuoteDetector.draftText(html: "<p>Hello &amp; welcome</p>")
        #expect(result.text == "Hello & welcome" && !result.hasQuote)
        #expect(QuoteDetector.draftText(html: "<div><br></div>").text.isEmpty)
    }
}
