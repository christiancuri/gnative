import Foundation
@testable import GNMime
import Testing

// MARK: - Quote dates, Gmail HTML

@Suite("GNMime Gmail HTML")
struct GmailHTMLTests {
    private let thursday: Int64 = 1_696_527_000 // 2023-10-05T17:30:00Z

    @Test func formatsInTheRequestedZone() {
        #expect(GmailHTML.formatQuoteDate(unix: thursday, utcOffsetSeconds: 0) == "5 Oct 2023 at 17:30:00")
        #expect(GmailHTML.formatQuoteDate(unix: thursday, utcOffsetSeconds: -3 * 3_600) == "5 Oct 2023 at 14:30:00")
        #expect(GmailHTML.formatQuoteDate(unix: thursday, utcOffsetSeconds: 9 * 3_600) == "6 Oct 2023 at 02:30:00")
    }

    @Test func matchesTheObservedFormat() {
        #expect(GmailHTML.formatQuoteDate(unix: 1_764_918_300, utcOffsetSeconds: 0) == "5 Dec 2025 at 07:05:00")
    }

    @Test func midnightIsZeroAndSecondsAreKept() {
        #expect(GmailHTML.formatQuoteDate(unix: 1_704_067_509, utcOffsetSeconds: 0) == "1 Jan 2024 at 00:05:09")
        #expect(GmailHTML.formatQuoteDate(unix: 1_704_110_400, utcOffsetSeconds: 0) == "1 Jan 2024 at 12:00:00")
    }

    @Test func datesBeforeTheEpochAndFarInTheFutureDoNotCrash() {
        #expect(GmailHTML.formatQuoteDate(unix: -86_400, utcOffsetSeconds: 0) == "31 Dec 1969 at 00:00:00")
        _ = GmailHTML.formatQuoteDate(unix: .max, utcOffsetSeconds: 3_600)
        _ = GmailHTML.formatQuoteDate(unix: .min, utcOffsetSeconds: -3_600)
    }

    private let ana = Mailbox(name: "Ana Beltrão", address: "ana@example.com")

    @Test func mailboxHTMLLinksTheAddress() {
        #expect(GmailHTML.mailbox(ana) == "Ana Beltrão &lt;<a href=\"mailto:ana@example.com\">ana@example.com</a>&gt;")
        #expect(GmailHTML.mailbox(Mailbox("bob@example.org")) == "&lt;<a href=\"mailto:bob@example.org\">bob@example.org</a>&gt;")
    }

    @Test func mailboxHTMLEscapesNames() {
        let html = GmailHTML.mailbox(Mailbox(name: "<script>\"x\" & co", address: "a@example.com"))
        #expect(html.hasPrefix("&lt;script&gt;\"x\" &amp; co &lt;"))
        #expect(!html.contains("<script>"))
    }

    @Test func attributionFollowsTheSpecFormat() {
        #expect(GmailHTML.attribution(date: "Thu, Oct 5, 2023 at 2:30 PM", from: ana)
            == "On Thu, Oct 5, 2023 at 2:30 PM, Ana Beltrão &lt;<a href=\"mailto:ana@example.com\">ana@example.com</a>&gt; wrote:")
    }

    @Test func attributionWithoutDate() {
        #expect(GmailHTML.attribution(date: nil, from: ana).hasSuffix("&gt; wrote:"))
        #expect(!GmailHTML.attribution(date: nil, from: ana).hasPrefix("On "))
    }

    @Test func quoteBlockHasTheGmailStructure() {
        #expect(GmailHTML.quoteBlock(attribution: "On X, Y wrote:", quoted: "<div>original</div>")
            == "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">On X, Y wrote:<br></div>"
            + "<blockquote class=\"gmail_quote\" style=\"margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex\">"
            + "<div>original</div></blockquote></div>")
    }

    @Test func forwardBlockListsTheOriginalHeadersWithoutABlockquote() {
        let header = GmailHTML.ForwardHeader(
            from: ana, date: "Thu, Oct 5, 2023 at 2:30 PM", subject: "Lunch & learn",
            to: [Mailbox(name: "Bob", address: "bob@example.org")], cc: [Mailbox("carol@example.net")]
        )
        let html = GmailHTML.forwardBlock(header, original: "<div>original</div>")
        #expect(html.hasPrefix(
            "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">---------- Forwarded message ---------<br>"
                + "From: <strong class=\"gmail_sendername\" dir=\"auto\">Ana Beltrão</strong>"
        ))
        #expect(html.contains("Date: Thu, Oct 5, 2023 at 2:30 PM<br>"))
        #expect(html.contains("Subject: Lunch &amp; learn<br>"))
        #expect(html.contains("To: <span dir=\"auto\">Bob &lt;<a href=\"mailto:bob@example.org\">bob@example.org</a>&gt;</span><br>"))
        #expect(html.contains("Cc: <span dir=\"auto\">&lt;<a href=\"mailto:carol@example.net\">carol@example.net</a>&gt;</span><br>"))
        #expect(html.hasSuffix("</div><br><br><div>original</div></div>"))
        #expect(!html.contains("blockquote"))
    }

    @Test func signatureWithAndWithoutDashes() {
        #expect(GmailHTML.signatureBlock(Signature(html: "<div>Ana</div>"))
            == "<div><br></div><span class=\"gmail_signature_prefix\">-- </span><br>"
            + "<div dir=\"ltr\" class=\"gmail_signature\" data-smartmail=\"gmail_signature\"><div>Ana</div></div>")
        #expect(GmailHTML.signatureBlock(.beforeQuote(html: "<div>Ana</div>"))
            == "<div dir=\"ltr\" class=\"gmail_signature\" data-smartmail=\"gmail_signature\"><div>Ana</div></div>")
    }

    @Test func signatureDefaults() {
        let standard = Signature(html: "x")
        #expect(standard.placement == .afterQuote)
        #expect(standard.dashes)
        let before = Signature.beforeQuote(html: "x")
        #expect(before.placement == .beforeQuote)
        #expect(!before.dashes)
    }
}

// MARK: - Seed pieces

@Suite("GNMime seed pieces")
struct SeedPieceTests {
    private let me = Mailbox(name: "Sam Tester", address: "sam@example.com")
    private let ana = Mailbox(name: "Ana Beltrão", address: "ana@example.org")
    private let bob = Mailbox(name: "Bob", address: "bob@example.net")
    private let carol = Mailbox("carol@example.net")
    private let mine = ["sam@example.com", "sam.alias@example.com"]

    private func headers(from: Mailbox, to: [Mailbox], cc: [Mailbox]) -> MessageHeaders {
        var headers = MessageHeaders()
        headers.messageID = "m3@example.org"
        headers.from = [from]
        headers.to = to
        headers.cc = cc
        return headers
    }

    @Test func replySubjectAddsThePrefixOnce() {
        #expect(Compose.replySubject("Lunch") == "Re: Lunch")
        #expect(Compose.replySubject("Re: Lunch") == "Re: Lunch")
        #expect(Compose.replySubject("RE: Lunch") == "RE: Lunch")
        #expect(Compose.replySubject("  re: Lunch  ") == "re: Lunch")
        #expect(Compose.replySubject("") == "Re: ")
    }

    @Test func forwardSubjectAddsThePrefixOnce() {
        #expect(Compose.forwardSubject("Lunch") == "Fwd: Lunch")
        #expect(Compose.forwardSubject("Fwd: Lunch") == "Fwd: Lunch")
        #expect(Compose.forwardSubject("FW: Lunch") == "FW: Lunch")
        #expect(Compose.forwardSubject("Re: Lunch") == "Fwd: Re: Lunch")
    }

    @Test func threadHeadersExtendTheReferences() {
        var original = MessageHeaders()
        original.messageID = "m3@x"
        original.references = ["m1@x", "m2@x"]
        original.inReplyTo = ["m2@x"]
        let thread = Compose.threadHeaders(original)
        #expect(thread.inReplyTo == "m3@x")
        #expect(thread.references == ["m1@x", "m2@x", "m3@x"])
    }

    @Test func threadHeadersFallBackToInReplyTo() {
        var original = MessageHeaders()
        original.messageID = "m2@x"
        original.inReplyTo = ["m1@x"]
        #expect(Compose.threadHeaders(original).references == ["m1@x", "m2@x"])
    }

    @Test func threadHeadersOfAFirstMessage() {
        var original = MessageHeaders()
        original.messageID = "m1@x"
        let thread = Compose.threadHeaders(original)
        #expect(thread.inReplyTo == "m1@x")
        #expect(thread.references == ["m1@x"])
        let empty = Compose.threadHeaders(MessageHeaders())
        #expect(empty.inReplyTo == nil)
        #expect(empty.references.isEmpty)
    }

    @Test func threadHeadersDedupeAndCapTheReferences() {
        var original = MessageHeaders()
        original.messageID = "m41@x"
        original.references = (1...40).map { "m\($0)@x" }
        let references = Compose.threadHeaders(original).references
        #expect(references.count == 25)
        #expect(references[0] == "m1@x")
        #expect(references[1] == "m18@x")
        #expect(references.last == "m41@x")

        var repeated = MessageHeaders()
        repeated.messageID = "a@x"
        repeated.references = ["a@x", "b@x", "a@x"]
        #expect(Compose.threadHeaders(repeated).references == ["a@x", "b@x"])
    }

    @Test func replyGoesToTheSender() {
        let context = ComposeContext(from: me, myAddresses: mine)
        let (to, cc) = Compose.replyRecipients(headers(from: ana, to: [me, bob], cc: [carol]), context, replyAll: false)
        #expect(to == [ana])
        #expect(cc.isEmpty)
    }

    @Test func replyPrefersReplyTo() {
        let context = ComposeContext(from: me, myAddresses: mine)
        var original = headers(from: ana, to: [me], cc: [])
        original.replyTo = [Mailbox("list@example.org")]
        #expect(Compose.replyRecipients(original, context, replyAll: false).to == [Mailbox("list@example.org")])
    }

    @Test func replyAllAddsEveryoneButMe() {
        let context = ComposeContext(from: me, myAddresses: mine)
        let original = headers(from: ana, to: [me, bob], cc: [carol, Mailbox("SAM.ALIAS@example.com")])
        let (to, cc) = Compose.replyRecipients(original, context, replyAll: true)
        #expect(to == [ana])
        #expect(cc == [bob, carol])
    }

    @Test func replyAllDoesNotRepeatPeopleAlreadyInTo() {
        let context = ComposeContext(from: me, myAddresses: mine)
        var original = headers(from: ana, to: [me, bob], cc: [carol])
        original.replyTo = [bob]
        let (to, cc) = Compose.replyRecipients(original, context, replyAll: true)
        #expect(to == [bob])
        #expect(cc == [carol])
    }

    @Test func replyingToMyOwnMessageGoesToItsRecipients() {
        let context = ComposeContext(from: me, myAddresses: mine)
        let original = headers(from: me, to: [ana, bob], cc: [carol])
        let single = Compose.replyRecipients(original, context, replyAll: false)
        #expect(single.to == [ana, bob])
        #expect(single.cc.isEmpty)
        let everyone = Compose.replyRecipients(original, context, replyAll: true)
        #expect(everyone.to == [ana, bob])
        #expect(everyone.cc == [carol])
    }

    @Test func replyingToANoteToMyselfKeepsMe() {
        let context = ComposeContext(from: me, myAddresses: mine)
        #expect(Compose.replyRecipients(headers(from: me, to: [me], cc: []), context, replyAll: true).to == [me])
    }

    @Test func theSelectedFromAliasAlsoCountsAsMe() {
        let alias = Mailbox(name: "Sam (work)", address: "sam@work.example.com")
        let context = ComposeContext(from: alias, myAddresses: ["sam@example.com"])
        #expect(Compose.replyRecipients(headers(from: ana, to: [alias, bob], cc: []), context, replyAll: true).cc == [bob])
    }

    @Test func replyFromPicksTheAliasThatReceivedTheMessage() {
        let work = Mailbox(name: "Sam (work)", address: "sam@work.example.com")
        let aliases = [me, work]
        #expect(Compose.replyFromAlias(headers(from: ana, to: [bob, work], cc: []), aliases: aliases, defaultSender: me) == work)
        #expect(Compose.replyFromAlias(headers(from: ana, to: [me], cc: []), aliases: aliases, defaultSender: me) == me)
        #expect(Compose.replyFromAlias(headers(from: ana, to: [bob], cc: []), aliases: aliases, defaultSender: me) == me)
        #expect(Compose.replyFromAlias(headers(from: ana, to: [bob], cc: [work]), aliases: aliases, defaultSender: me) == work)
    }

    @Test func emlFilenamesAreSafe() {
        #expect(Compose.emlFilename("Lunch tomorrow?") == "Lunch tomorrow-.eml")
        #expect(Compose.emlFilename("a/b\\c:d") == "a-b-c-d.eml")
        #expect(Compose.emlFilename("") == "message.eml")
        #expect(Compose.emlFilename("...") == "message.eml")
        #expect(Compose.emlFilename("Relatório final") == "Relatório final.eml")
        #expect(Compose.emlFilename(String(repeating: "x", count: 500)).count <= 124)
        #expect(Compose.emlFilename("line\nbreak") == "line-break.eml")
    }

    @Test func editorHTMLOrdersQuoteAndSignature() {
        let after = Signature(html: "<div>Sig</div>")
        let before = Signature.beforeQuote(html: "<div>Sig</div>")
        let empty = "<div dir=\"ltr\"><br></div>"
        let sigAfter = GmailHTML.signatureBlock(after)
        let sigBefore = GmailHTML.signatureBlock(before)
        #expect(Compose.editorHTML(quote: "<Q>", signature: after) == "\(empty)<br><Q>\(sigAfter)")
        #expect(Compose.editorHTML(quote: "<Q>", signature: before) == "\(empty)\(sigBefore)<br><Q>")
        #expect(Compose.editorHTML(quote: "<Q>", signature: nil) == "\(empty)<br><Q>")
        #expect(Compose.editorHTML(quote: nil, signature: after) == "\(empty)\(sigAfter)")
        #expect(Compose.editorHTML(quote: nil, signature: nil) == empty)
    }
}
