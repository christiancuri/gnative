import Foundation
import GNCore
@testable import GNWeb
import Testing

@MainActor
struct ComposerModelTests {
    static let personal = AccountID("personal")
    static let atelier = AccountID("atelier")
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
    static let now = Date(timeIntervalSince1970: 1_766_000_000)

    static let senders = [
        ComposerSender(accountID: personal, accountName: "Personal", name: "Lia Duarte", email: "lia.duarte@gmail.example"),
        ComposerSender(accountID: atelier, accountName: "Atelier", name: "Lia Duarte", email: "lia@atelier.example"),
        ComposerSender(accountID: atelier, accountName: "Atelier", name: "Atelier Studio", email: "studio@atelier.example", isAlias: true),
    ]
    static let signatures: [AccountID: [ComposerSignature]] = [
        personal: [ComposerSignature(id: "p1", name: "Personal", html: "<div>Lia</div>")],
        atelier: [
            ComposerSignature(id: "a1", name: "Studio", html: "<div>Lia Duarte, Atelier</div>"),
            ComposerSignature(id: "a2", name: "Short", html: "<div>L.</div>"),
        ],
    ]

    static func source(from: String = "tomas@nodo.example", to: [String] = ["lia@atelier.example"], cc: [String] = []) -> ReplySource {
        ReplySource(
            threadKey: ThreadKey(accountID: atelier, threadID: "t1"), messageID: "m1",
            sender: EmailAddress(name: "Tomás Reis", email: from), to: to.map { EmailAddress(email: $0) }, cc: cc.map { EmailAddress(email: $0) },
            subject: "Q1 roadmap", date: now, plainText: "Can you send the deck?"
        )
    }

    func make(mode: ComposerMode = .new, source: ReplySource? = nil, to: [EmailAddress] = []) -> ComposerModel {
        ComposerModel(
            mode: mode, source: source, senders: Self.senders, signatures: Self.signatures,
            defaultSignatures: [Self.atelier: "a1"], initialTo: to, calendar: Self.calendar, clock: { Self.now }
        )
    }

    @Test func aSnapshotKeepsEverythingEvenWithoutARecipient() {
        let model = make(mode: .reply, source: Self.source())
        model.to = []
        model.subject = "Re: Q1 roadmap"
        #expect(model.makeOutgoing(html: "<div>Hi</div>", plainText: "Hi") == nil)
        let draft = model.snapshot(html: "<div>Hi</div>", plainText: "Hi")
        #expect(draft.draftID == model.id && draft.subject == "Re: Q1 roadmap" && draft.html == "<div>Hi</div>")
        model.restore(draft)
        #expect(model.subject == "Re: Q1 roadmap" && model.bodyHTML == "<div>Hi</div>")
    }

    @Test func replyGoesToTheSenderAndKeepsTheReceivingAddress() {
        let model = make(mode: .reply, source: Self.source())
        #expect(model.to.map(\.email) == ["tomas@nodo.example"])
        #expect(model.cc.isEmpty)
        #expect(model.subject == "Re: Q1 roadmap")
        #expect(model.from.email == "lia@atelier.example")
        #expect(model.accountID == Self.atelier)
    }

    @Test func replyAllDropsMeAndDuplicates() {
        let source = Self.source(to: ["lia@atelier.example", "Ana@nodo.example"], cc: ["ana@nodo.example", "tomas@nodo.example", "studio@atelier.example"])
        let model = make(mode: .replyAll, source: source)
        #expect(model.to.map(\.email) == ["tomas@nodo.example"])
        #expect(model.cc.map(\.email) == ["Ana@nodo.example"])
        #expect(model.showsCc)
    }

    @Test func replyToMyOwnMessageGoesToItsRecipients() {
        let model = make(mode: .reply, source: Self.source(from: "lia@atelier.example", to: ["tomas@nodo.example"]))
        #expect(model.to.map(\.email) == ["tomas@nodo.example"])
    }

    @Test func replyToPrefersReplyToHeader() {
        var source = Self.source()
        source.replyTo = EmailAddress(email: "team@nodo.example")
        #expect(make(mode: .reply, source: source).to.map(\.email) == ["team@nodo.example"])
    }

    @Test func forwardHasNoRecipientsAndQuotesTheMessage() {
        let model = make(mode: .forward, source: Self.source())
        #expect(model.to.isEmpty)
        #expect(model.subject == "Fwd: Q1 roadmap")
        #expect(model.bodyHTML.contains("Forwarded message"))
        #expect(model.bodyHTML.contains("Can you send the deck?"))
    }

    @Test func subjectPrefixIsNotDoubled() {
        #expect(ComposerReply.subject(mode: .reply, original: "RE: hi") == "RE: hi")
        #expect(ComposerReply.subject(mode: .forward, original: "Fw: hi") == "Fw: hi")
        #expect(ComposerReply.subject(mode: .new, original: " hi ") == "hi")
    }

    @Test func quoteEscapesTheAttribution() {
        var source = Self.source()
        source.sender = EmailAddress(name: "<b>x</b>", email: "x@nodo.example")
        let html = ComposerReply.quoteHTML(mode: .reply, source: source, calendar: Self.calendar)
        #expect(!html.contains("<b>x</b>"))
        #expect(html.contains("gmail_quote"))
    }

    @Test func switchingAccountChangesSignatureAndColourSource() {
        let model = make()
        #expect(model.from.accountID == Self.personal)
        #expect(model.selectedSignatureID == "p1")
        let revision = model.signatureRevision
        model.from = Self.senders[1]
        #expect(model.accountID == Self.atelier)
        #expect(model.selectedSignatureID == "a1")
        #expect(model.signatureRevision == revision + 1)
        model.from = Self.senders[0]
        #expect(model.selectedSignatureID == "p1")
    }

    @Test func aChosenSignatureSurvivesAnAccountSwitch() {
        let model = make()
        model.from = Self.senders[1]
        model.chooseSignature("a2")
        model.from = Self.senders[2]
        #expect(model.selectedSignatureID == "a2")
        model.chooseSignature(nil)
        #expect(model.selectedSignature == nil)
    }

    @Test func sendNeedsARecipient() {
        let model = make()
        #expect(model.blocker == .noRecipients)
        #expect(!model.canSend)
        #expect(model.makeOutgoing(html: "<div>x</div>", plainText: "x") == nil)
        model.addRecipient(EmailAddress(email: "tomas@nodo.example"), to: .to)
        #expect(model.canSend)
    }

    @Test func invalidAddressBlocksSend() {
        let model = make(to: [EmailAddress(email: "tomas@nodo")])
        #expect(model.blocker == .invalidAddress("tomas@nodo"))
        model.removeRecipient(EmailAddress(email: "tomas@nodo"), from: .to)
        model.addRecipient(EmailAddress(email: "tomas@nodo.example"), to: .bcc)
        #expect(model.blocker == nil)
    }

    @Test func warningsForEmptySubjectAndBody() {
        let model = make(to: [EmailAddress(email: "tomas@nodo.example")])
        #expect(model.warnings == [.emptySubject, .emptyBody])
        model.subject = "Hi"
        model.bodyIsEmpty = false
        #expect(model.warnings.isEmpty)
    }

    @Test func outgoingCarriesEverything() throws {
        let model = make(mode: .reply, source: Self.source())
        model.addAttachment(ComposerAttachment(id: "f1", filename: "deck.pdf", byteCount: 1_400_000, mimeType: "application/pdf"))
        let draft = try #require(model.makeOutgoing(html: "<div>ok</div>", plainText: "ok"))
        #expect(draft.to.map(\.email) == ["tomas@nodo.example"])
        #expect(draft.attachments.map(\.filename) == ["deck.pdf"])
        #expect(draft.inReplyTo?.threadID == "t1")
        #expect(draft.mode == .reply)
        #expect(draft.scheduledAt == nil)
        #expect(model.attachmentSummary == "1 file, 1.4 MB")
    }

    @Test func scheduling() throws {
        let model = make(to: [EmailAddress(email: "tomas@nodo.example")])
        #expect(throws: ComposerModel.ScheduleError.tooSoon) { try model.setSchedule(Self.now.addingTimeInterval(30)) }
        let later = Self.now.addingTimeInterval(3600 * 20)
        try model.setSchedule(later)
        #expect(model.makeOutgoing(html: "", plainText: "")?.scheduledAt == later)
        #expect(model.sendTitle.hasPrefix("Schedule"))
        try model.setSchedule(nil)
        #expect(model.sendTitle == "Send from Personal")
    }

    @Test func presetsAreInTheFutureAndOrdered() {
        let presets = SendLaterPreset.presets(now: Self.now, calendar: Self.calendar)
        #expect(presets.count >= 2)
        #expect(presets.allSatisfy { $0.date > Self.now })
        #expect(presets == presets.sorted { $0.date < $1.date })
    }

    @Test func draftStateFollowsEdits() {
        let model = make()
        #expect(model.draftStatusText() == "")
        model.draftSaved(at: Self.now)
        #expect(model.draftStatusText() == "Draft saved just now")
        #expect(model.draftStatusText(short: true) == "Draft saved")
        model.subject = "x"
        #expect(model.draftState == .unsaved)
    }

    @Test func draftRowIsADraftOfTheSenderAccount() {
        let model = make(to: [EmailAddress(name: "Tomás Reis", email: "tomas@nodo.example")])
        model.subject = "Hello"
        let row = model.draftRow()
        #expect(row.isDraft)
        #expect(row.key.accountID == Self.personal)
        #expect(row.senderName == "To Tomás Reis")
    }

    @Test func templatesFillVariablesAndSubject() {
        let model = make(to: [EmailAddress(name: "Tomás Reis", email: "tomas@nodo.example")])
        let template = ComposerTemplate(
            id: "t", name: "Intro", subject: "Hello {{ recipient.first_name }}",
            bodyHTML: "<div>Hi {{ recipient.first_name }}, {{ custom.Topic | the roadmap }} - {{ nope }} {{ from.full_name }}</div>"
        )
        let result = model.applyTemplate(template)
        #expect(model.subject == "Hello Tomás")
        #expect(result.html == "<div>Hi Tomás, the roadmap - {{ nope }} Lia Duarte</div>")
        #expect(model.template == template)
    }

    @Test func templateVariablesAreEscapedInHTML() {
        let context = ComposerTemplates.Context(
            recipient: EmailAddress(name: "A <b>", email: "a@x.example"), now: Self.now, calendar: Self.calendar
        )
        #expect(ComposerTemplates.expand("{{ recipient.full_name }}", context: context, html: true) == "A &lt;b&gt;")
        #expect(ComposerTemplates.expand("{{ now.date_short }}", context: context) == "12/17/25")
    }

    @Test func addressParsing() {
        #expect(EmailAddress.parse("Tomás Reis <tomas@nodo.example>") == EmailAddress(name: "Tomás Reis", email: "tomas@nodo.example"))
        #expect(EmailAddress.parse("\"Reis, Tomás\" <tomas@nodo.example>")?.name == "Reis, Tomás")
        #expect(EmailAddress.parse("not an address") == nil)
        #expect(EmailAddress.parseList("a@x.example, B <b@y.example>; c@z.example").map(\.email) == ["a@x.example", "b@y.example", "c@z.example"])
        #expect(EmailAddress.isValid("a@x.example"))
        #expect(!EmailAddress.isValid("a@x"))
        #expect(EmailAddress(name: "Tomás Reis", email: "t@x.example").initials == "TR")
    }
}
