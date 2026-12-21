// swiftlint:disable line_length
// Justification: the HTML and text fixtures are ported verbatim from legacy/crates/gn-mime/src/quote.rs and read best on one line.
import Foundation
@testable import GNMime
import Testing

@Suite("GNMime quote detection (HTML)")
struct QuoteHTMLTests {
    private func split(_ html: String) -> QuoteSplit { QuoteDetector.splitHTML(html) }

    @Test func gmailQuoteIsCutWithItsAttribution() throws {
        let html = "<div dir=\"ltr\">Sounds good, see you then.</div><br>"
            + "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">On Mon, Oct 2, 2023 at 10:15 AM Ana &lt;<a href=\"mailto:ana@example.com\">ana@example.com</a>&gt; wrote:<br></div>"
            + "<blockquote class=\"gmail_quote\" style=\"margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex\">Lunch tomorrow?</blockquote></div>"
        let result = split(html)
        #expect(result.kind == .gmail)
        #expect(result.body == "<div dir=\"ltr\">Sounds good, see you then.</div><br>")
        #expect(try #require(result.quoted).hasPrefix("<div class=\"gmail_quote\">"))
        #expect(try #require(result.quoted).contains("Lunch tomorrow?"))
    }

    @Test func newerGmailContainerClassIsRecognized() {
        let html = "<div dir=\"ltr\">Reply</div><br><div class=\"gmail_quote gmail_quote_container\"><div dir=\"ltr\" class=\"gmail_attr\">On X wrote:</div><blockquote class=\"gmail_quote\">orig</blockquote></div>"
        let result = split(html)
        #expect(result.kind == .gmail)
        #expect(result.body == "<div dir=\"ltr\">Reply</div><br>")
    }

    @Test func legacyGmailExtraWrapperStillCutsAtTheQuote() {
        let html = "<div>Thanks!</div><div class=\"gmail_extra\"><br><div class=\"gmail_quote\">On X, Y wrote:<br><blockquote class=\"gmail_quote\">orig</blockquote></div></div>"
        let result = split(html)
        #expect(result.body == "<div>Thanks!</div><div class=\"gmail_extra\"><br>")
        #expect(result.kind == .gmail)
    }

    @Test func appleMailCiteBlockquote() throws {
        let html = "<html><body><div>My reply</div><br><blockquote type=\"cite\"><div>On Oct 3, 2023, at 2:30 PM, Ana &lt;ana@example.com&gt; wrote:</div><br class=\"\"><div>Original text</div></blockquote></body></html>"
        let result = split(html)
        #expect(result.kind == .cite)
        #expect(result.body == "<html><body><div>My reply</div><br>")
        #expect(try #require(result.quoted).hasPrefix("<blockquote type=\"cite\">"))
    }

    @Test func oldAppleMailAttributionOutsideTheBlockquoteIsIncluded() throws {
        let html = "<div>My reply</div><div>On Oct 3, 2023, at 2:30 PM, Ana wrote:</div><blockquote type=\"cite\">Original</blockquote>"
        let result = split(html)
        #expect(result.body == "<div>My reply</div>")
        #expect(try #require(result.quoted).hasPrefix("<div>On Oct 3"))
    }

    @Test func thunderbirdCitePrefix() {
        let html = "<p>Reply here</p><div class=\"moz-cite-prefix\">On 10/3/23 2:30 PM, Ana wrote:<br></div><blockquote type=\"cite\" cite=\"mid:abc@example.com\">Original</blockquote>"
        let result = split(html)
        #expect(result.kind == .thunderbird)
        #expect(result.body == "<p>Reply here</p>")
    }

    @Test func outlookWebReplyIncludesTheHR() {
        let html = "<div>Reply text</div><div id=\"appendonsend\"></div><hr style=\"display:inline-block;width:98%\" tabindex=\"-1\">"
            + "<div id=\"divRplyFwdMsg\" dir=\"ltr\"><font><b>From:</b> Ana<br><b>Sent:</b> Monday</font></div><div>Original</div>"
        let result = split(html)
        #expect(result.kind == .outlook)
        #expect(result.body == "<div>Reply text</div>")
    }

    @Test func outlookPrefixedIDsAndBorders() {
        #expect(split("<div>Hi</div><div id=\"x_divRplyFwdMsg\">From: Ana</div>").kind == .outlook)
        let bordered = split("<p>Hi</p><div style=\"border:none;border-top:solid #E1E1E1 1.0pt;padding:3.0pt 0in 0in 0in\"><p class=\"MsoNormal\"><b>From:</b> Ana</p></div>")
        #expect(bordered.kind == .outlook)
        #expect(bordered.body == "<p>Hi</p>")
        #expect(split("<p>Hi</p><div style=\"border:none;border-top:solid #B5C4DF 1.0pt\">From: Ana</div>").kind == .outlook)
    }

    @Test func yahooQuoted() {
        let result = split("<div>Reply</div><div class=\"yahoo_quoted\" id=\"yiv1\"><div>On Monday, Ana wrote:</div>Original</div>")
        #expect(result.kind == .yahoo)
        #expect(result.body == "<div>Reply</div>")
    }

    @Test func plainBlockquoteAfterAnAttributionIsAQuote() {
        let result = split("<p>Reply</p><p>On Tuesday, Ana wrote:</p><blockquote>Original</blockquote>")
        #expect(result.kind == .blockquote)
        #expect(result.body == "<p>Reply</p>")
    }

    @Test func aBlockquoteThatIsJustContentIsNotAQuote() {
        #expect(split("<p>As Einstein said:</p><blockquote>Imagination is more important than knowledge.</blockquote><p>Discuss.</p>").quoted == nil)
        #expect(split("<p>Intro paragraph with no attribution.</p><blockquote>Just a pull quote.</blockquote>").quoted == nil)
    }

    @Test func forwardedMessagesAreNotQuotes() {
        let html = "<div>FYI</div><div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">---------- Forwarded message ---------<br>From: Ana</div>content</div>"
        #expect(split(html).quoted == nil)
    }

    @Test func aMessageThatIsAllQuoteIsNotCut() {
        let html = "<div class=\"gmail_quote\">On X wrote:<blockquote>orig</blockquote></div>"
        let result = split(html)
        #expect(result.quoted == nil)
        #expect(result.body == html)
        // Only space and breaks before the quote does not count either.
        #expect(split("<div><br></div><div class=\"gmail_quote\">x</div>").quoted == nil)
    }

    @Test func htmlWithoutAQuoteIsReturnedWhole() {
        let html = "<div>Hello <b>world</b></div>"
        let result = split(html)
        #expect(result.body == html)
        #expect(result.quoted == nil)
        #expect(result.kind == nil)
        #expect(!QuoteDetector.hasQuotedHTML(html))
        #expect(split("").body == "")
    }

    @Test func theEarliestMarkerWins() {
        #expect(split("<div>Reply</div><div class=\"yahoo_quoted\">a<div class=\"gmail_quote\">b</div></div>").kind == .yahoo)
    }

    @Test func classAndAttributeMatchingIsCaseInsensitiveAndExact() {
        #expect(split("<div>Reply</div><DIV CLASS='Gmail_Quote'>x</DIV>").kind == .gmail)
        // gmail_quote_foo is not Gmail's class.
        #expect(split("<div>Reply</div><div class=\"gmail_quote_foo\">x</div>").quoted == nil)
    }

    @Test func detectionStaysLinearOnHostileHTML() {
        let start = ContinuousClock.now
        // Thousands of blockquotes without attribution.
        #expect(split("<p>hello</p>" + String(repeating: "<blockquote>x</blockquote>", count: 40_000)).quoted == nil)
        // Thousands of refused candidates (inside a forward).
        _ = split("<p>note</p><div class=\"gmail_quote\">---------- Forwarded message ---------"
            + String(repeating: "<blockquote type=\"cite\">x</blockquote>", count: 40_000))
        // A false attribution before every blockquote.
        _ = split("<p>hello</p>" + String(repeating: "<p>On x wrote:</p><blockquote>y</blockquote>", count: 20_000))
        // Lots of text before the first candidate.
        #expect(split(String(repeating: "word ", count: 200_000) + "<div class=\"gmail_quote\">q</div>").quoted != nil)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func hostileHTMLDoesNotCrash() {
        for html in ["<div class=\"gmail_quote", "<blockquote type=", "<blockquote", "<<<blockquote type=cite>>>", "<div id=\"divRplyFwdMsg\"",
                     "<hr><div id=divRplyFwdMsg>", "wrote:<blockquote>", "<blockquote type=\"cite\">only"] {
            _ = split(html)
        }
    }
}

@Suite("GNMime quote detection (text)")
struct QuoteTextTests {
    private func split(_ text: String) -> QuoteSplit { QuoteDetector.splitText(text) }

    @Test func englishAttributionWithQuotedLines() throws {
        let text = "Sounds good.\n\nOn Mon, Oct 2, 2023 at 10:15 AM Ana <ana@example.com> wrote:\n> Lunch tomorrow?\n> Noon?\n"
        let result = split(text)
        #expect(result.kind == .textAttribution)
        #expect(result.body == "Sounds good.\n\n")
        #expect(try #require(result.quoted).hasPrefix("On Mon, Oct 2"))
    }

    @Test func attributionWrappedOverTwoLines() {
        let text = "Reply\n\nOn Mon, Oct 2, 2023 at 10:15 AM Ana Beltrão <ana.beltrao@example.com>\nwrote:\n\n> text\n"
        let result = split(text)
        #expect(result.kind == .textAttribution)
        #expect(result.body == "Reply\n\n")
    }

    @Test func attributionsInOtherLanguages() {
        let cases = [
            "Em seg., 2 de out. de 2023 às 10:15, Ana <ana@example.com> escreveu:",
            "El lun, 2 oct 2023 a las 10:15, Ana <ana@example.com> escribió:",
            "Le lun. 2 oct. 2023 à 10:15, Ana <ana@example.com> a écrit :",
            "Am 02.10.2023 um 10:15 schrieb Ana <ana@example.com>:",
            "Il giorno lun 2 ott 2023 alle ore 10:15 Ana <ana@example.com> ha scritto:",
            "Op ma 2 okt. 2023 om 10:15 schreef Ana <ana@example.com>:",
            "В пн, 2 окт. 2023 г. в 10:15, Ana <ana@example.com> написал:",
            "Dne po 2. 10. 2023 v 10:15 uživatel Ana <ana@example.com> napsal:",
            "2023年10月2日(月) 10:15 Ana <ana@example.com>さんは書きました：",
            "2023年10月2日 10:15,Ana <ana@example.com> 写道：",
        ]
        for attribution in cases {
            let result = split("My reply\n\n\(attribution)\n> original\n> more\n")
            #expect(result.quoted != nil, Comment(rawValue: attribution))
            #expect(result.body == "My reply\n\n", Comment(rawValue: attribution))
        }
    }

    @Test func quotedBlockWithoutAnAttribution() {
        let result = split("Answer inline.\n\n> first line\n> second line\n\nMore.")
        #expect(result.kind == .textPrefix)
        #expect(result.body == "Answer inline.\n\n")
    }

    @Test func aSingleStrayQuotedLineIsNotAQuote() {
        #expect(split("Look at this:\n> just one line\nand then I continue talking about it.").quoted == nil)
    }

    @Test func aSingleQuotedLineAtTheEndIsAQuote() {
        #expect(split("Thanks!\n> original one-liner").kind == .textPrefix)
    }

    @Test func originalMessageSeparator() throws {
        let text = "Reply.\n\n-----Original Message-----\nFrom: Ana\nSent: Monday\nTo: Bob\nSubject: Hi\n\nOriginal body"
        let result = split(text)
        #expect(result.kind == .textSeparator)
        #expect(result.body == "Reply.\n\n")
        #expect(try #require(result.quoted).hasPrefix("-----Original Message-----"))
    }

    @Test func outlookHeaderBlockWithoutASeparator() {
        let text = "Thanks, will do.\n\nFrom: Ana Beltrão <ana@example.com>\nSent: Monday, October 2, 2023 10:15 AM\nTo: Bob <bob@example.com>\nSubject: Lunch\n\nOriginal"
        let result = split(text)
        #expect(result.kind == .textSeparator)
        #expect(result.body == "Thanks, will do.\n\n")
    }

    @Test func outlookUnderscoreLineIsPartOfTheQuote() throws {
        let text = "Done.\n\n________________________________\nFrom: Ana\nSent: Monday\nTo: Bob\nSubject: Hi\n"
        #expect(try #require(split(text).quoted).hasPrefix("____"))
    }

    @Test func localizedOutlookHeaders() {
        #expect(split("Ok.\n\nDe: Ana\nEnviado: segunda-feira\nPara: Bob\nAssunto: Almoço\n\nOriginal").quoted != nil)
        #expect(split("Ok.\n\nVon: Ana\nGesendet: Montag\nAn: Bob\nBetreff: Mittag\n\nOriginal").quoted != nil)
    }

    @Test func twoHeaderLikeLinesAreNotAQuote() {
        #expect(split("Notes:\n\nFrom: the team\nTo: everyone\n\nPlease read.").quoted == nil)
    }

    @Test func forwardedMessageHeadersAreNotAQuote() {
        let text = "FYI\n\n---------- Forwarded message ---------\nFrom: Ana <ana@example.com>\nDate: Mon, Oct 2, 2023 at 10:15 AM\nSubject: Lunch\nTo: Bob <bob@example.com>\n\nOriginal"
        #expect(split(text).quoted == nil)
    }

    @Test func aTextThatIsAllQuoteIsNotCut() {
        #expect(split("> quoted\n> only\n").quoted == nil)
        #expect(split("").body == "")
        #expect(!QuoteDetector.hasQuotedText("hello"))
    }

    @Test func windowsLineEndings() throws {
        let text = "Reply\r\n\r\nOn Mon, Oct 2, 2023 at 10:15 AM Ana <ana@example.com> wrote:\r\n> hi\r\n> there\r\n"
        let result = split(text)
        #expect(result.body == "Reply\r\n\r\n")
        #expect(try #require(result.quoted).hasPrefix("On Mon"))
    }

    @Test func attributionWithoutQuotedLinesIsNotCut() {
        #expect(split("On Monday Ana wrote:\nthis is not quoted with markers\nand goes on.").quoted == nil)
    }

    @Test func detectionStaysLinearOnHostileText() {
        let start = ContinuousClock.now
        #expect(split(String(repeating: "From: x\n", count: 100_000)).quoted == nil)
        _ = split(String(repeating: "> a\nb\n", count: 100_000))
        #expect(split(String(repeating: "On x wrote:\nnot quoted\n", count: 50_000)).quoted == nil)
        #expect(split(String(repeating: "x", count: 2_000_000)).quoted == nil)
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}

@Suite("GNMime unsubscribe")
struct UnsubscribeTests {
    private func headers(_ value: String, post: String? = nil) -> MessageHeaders {
        var headers = MessageHeaders()
        headers.listUnsubscribe = value
        headers.listUnsubscribePost = post
        return headers
    }

    @Test func rfc8058OneClickNeedsHTTPSAndThePostHeader() throws {
        let found = try #require(Unsubscribe.parse(headers(
            "<mailto:unsub@lists.example.com?subject=unsubscribe>, <https://lists.example.com/u/abc123>", post: "List-Unsubscribe=One-Click"
        )))
        #expect(found.oneClick?.absoluteString == "https://lists.example.com/u/abc123")
        #expect(found.http?.absoluteString == "https://lists.example.com/u/abc123")
        let mailto = try #require(found.mailto)
        #expect(mailto.address == "unsub@lists.example.com")
        #expect(mailto.subject == "unsubscribe")
        #expect(mailto.body == nil)
    }

    @Test func withoutThePostHeaderThereIsNoOneClick() throws {
        let found = try #require(Unsubscribe.parse(headers("<https://lists.example.com/u/abc123>")))
        #expect(found.oneClick == nil)
        #expect(found.http != nil)
        // The header's POST is not enough for an http link (RFC 8058 requires HTTPS).
        let insecure = try #require(Unsubscribe.parse(headers("<http://lists.example.com/u/abc123>", post: "List-Unsubscribe=One-Click")))
        #expect(insecure.oneClick == nil)
        #expect(insecure.http != nil)
    }

    @Test func mailtoOnlyWithSubjectAndBodyDecoded() throws {
        let found = try #require(Unsubscribe.parse(headers("<mailto:leave@example.org?subject=Remove%20me&body=Please+remove%20me>")))
        #expect(found.oneClick == nil && found.http == nil)
        let mailto = try #require(found.mailto)
        #expect(mailto.address == "leave@example.org")
        #expect(mailto.subject == "Remove me")
        #expect(mailto.body == "Please remove me")
    }

    @Test func unsupportedSchemesAndGarbageAreIgnored() {
        #expect(Unsubscribe.parse(headers("<ftp://x.example/u>, <javascript:alert(1)>")) == nil)
        #expect(Unsubscribe.parse(headers("no brackets here")) == nil)
        #expect(Unsubscribe.parse(MessageHeaders()) == nil)
        #expect(Unsubscribe.parse(headers("<mailto:not an address>")) == nil)
    }

    @Test func aCommaInsideTheURLDoesNotSplitIt() throws {
        let found = try #require(Unsubscribe.parse(headers("<https://x.example/u?ids=1,2,3>")))
        #expect(found.http?.absoluteString == "https://x.example/u?ids=1,2,3")
    }
}

// swiftlint:enable line_length
