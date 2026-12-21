import Foundation
import GNCore
@testable import GNWeb
import Testing

struct ConversationPrintDocumentTests {
    private func content() -> ConversationContent {
        let png = Data([1, 2, 3])
        let first = ConversationMessage(
            id: "m1", sender: ConversationParticipant(name: "Marina <b>", email: "marina@example.test"),
            to: [ConversationParticipant(name: "Lia", email: "lia@example.test", isMe: true)], date: Date(timeIntervalSince1970: 0),
            html: "<p>Hi</p><img src=\"cid:logo\"><img src=\"https://tracker.example/x.gif\">", plainText: "Hi",
            attachments: [ConversationAttachment(id: "p1", filename: "plan.pdf", byteCount: 2_000, mimeType: "application/pdf")],
            inline: ["logo": InlineResource(data: png, mimeType: "image/png")]
        )
        let second = ConversationMessage(
            id: "m2", sender: ConversationParticipant(name: "", email: "x@example.test"), date: Date(timeIntervalSince1970: 60), plainText: "a < b"
        )
        let key = ThreadKey(accountID: AccountID("a"), threadID: "t")
        return ConversationContent(key: key, subject: "Plan <1>", accountName: "Atelier", messages: [first, second])
    }

    @Test func buildsOnePageWithEveryMessageAndEscapesText() {
        let html = ConversationPrintDocument.html(content(), timeZone: TimeZone(identifier: "UTC") ?? .current)
        #expect(html.contains("<h1>Plan &lt;1&gt;</h1>"))
        #expect(html.contains("Marina &lt;b&gt;"))
        #expect(html.contains("2 messages"))
        #expect(html.contains("<pre>a &lt; b</pre>"))
        #expect(html.contains("plan.pdf (2 KB)"))
        #expect(html.contains("Thu, Jan 1, 1970 at 00:00"))
    }

    @Test func inlineImagesBecomeDataURLsAndTheBlockingPolicyStays() {
        let html = ConversationPrintDocument.html(content())
        #expect(html.contains("src=\"data:image/png;base64,AQID\""))
        #expect(!html.contains("cid:logo"))
        #expect(html.contains("img-src data:"))
        #expect(html.contains("default-src 'none'"))
    }
}
