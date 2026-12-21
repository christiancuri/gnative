import Foundation
import GNCore
import Observation

public enum SendBlocker: Hashable, Sendable {
    case noRecipients
    case invalidAddress(String)
    case alreadySending
}

public enum SendWarning: Hashable, Sendable {
    case emptySubject
    case emptyBody
}

/// State of one message being written, shared by the right-hand panel and the own window. It knows nothing about
/// the store or the web view: the editor reports the body, the app turns `ComposerIntent`s into work.
@MainActor
@Observable
public final class ComposerModel: Identifiable {
    public let id = UUID()
    public let mode: ComposerMode
    public let source: ReplySource?
    public private(set) var senders: [ComposerSender]
    public let signatures: [AccountID: [ComposerSignature]]
    public let templates: [ComposerTemplate]
    public let calendar: Calendar

    /// Who sends. Changing it swaps the signature (unless the user picked one) and, through `accountID`, the colour.
    public var from: ComposerSender {
        didSet {
            guard from != oldValue else { return }
            if signatureIsAutomatic { selectedSignatureID = defaultSignatureID(for: from.accountID) }
            signatureRevision += 1
            markEdited()
        }
    }
    public var to: [EmailAddress] { didSet { markEdited() } }
    public var cc: [EmailAddress] { didSet { markEdited() } }
    public var bcc: [EmailAddress] { didSet { markEdited() } }
    public var showsCc: Bool
    public var showsBcc: Bool
    public var subject: String { didSet { markEdited() } }
    /// Editor HTML, kept in step by the editor bridge.
    public var bodyHTML: String
    public var bodyIsEmpty = true
    public private(set) var attachments: [ComposerAttachment] = []
    public private(set) var selectedSignatureID: String?
    /// Bumped whenever the editor has to rewrite the signature.
    public private(set) var signatureRevision = 0
    public private(set) var template: ComposerTemplate?
    public private(set) var schedule: Date?
    public private(set) var draftState: DraftState = .unsaved
    public var isSending = false
    /// The model was rebuilt from a sent message (undo send): its body already holds the signature.
    public private(set) var isRestored = false
    /// The AI bar of the window (and the panel) is open.
    public var isAIBarOpen = false
    public var aiPrompt = ""
    public private(set) var isAIWriting = false

    private var signatureIsAutomatic = true
    private let clock: @MainActor () -> Date
    private let defaultSignatures: [AccountID: String]
    @ObservationIgnored public var onIntent: (ComposerIntent) -> Void = { _ in }

    public init(
        mode: ComposerMode = .new,
        source: ReplySource? = nil,
        senders: [ComposerSender],
        preferredSender: ComposerSender? = nil,
        signatures: [AccountID: [ComposerSignature]] = [:],
        defaultSignatures: [AccountID: String] = [:],
        templates: [ComposerTemplate] = [],
        initialTo: [EmailAddress] = [],
        calendar: Calendar = .current,
        clock: @escaping @MainActor () -> Date = { Date() }
    ) {
        precondition(!senders.isEmpty, "a composer needs at least one sender")
        self.mode = mode
        self.source = source
        self.senders = senders
        self.signatures = signatures
        self.defaultSignatures = defaultSignatures
        self.templates = templates
        self.calendar = calendar
        self.clock = clock
        let chosen = Self.initialSender(mode: mode, source: source, senders: senders, preferred: preferredSender)
        from = chosen
        selectedSignatureID = defaultSignatures[chosen.accountID] ?? signatures[chosen.accountID]?.first?.id
        bcc = []
        showsBcc = false
        if let source, mode != .new {
            let mine = Set(senders.map { $0.email.lowercased() })
            let people = ComposerReply.recipients(mode: mode, source: source, me: mine)
            to = people.to
            cc = people.cc
            showsCc = !people.cc.isEmpty
            subject = ComposerReply.subject(mode: mode, original: source.subject)
            bodyHTML = ComposerReply.quoteHTML(mode: mode, source: source, calendar: calendar)
        } else {
            to = initialTo
            cc = []
            showsCc = false
            subject = ""
            bodyHTML = ""
        }
    }

    /// The account that received the message answers it; for a new message, the preferred one or the first.
    static func initialSender(mode: ComposerMode, source: ReplySource?, senders: [ComposerSender], preferred: ComposerSender?) -> ComposerSender {
        if let source, mode != .new {
            let received = Set((source.to + source.cc).map { $0.email.lowercased() })
            if let match = senders.first(where: { $0.accountID == source.threadKey.accountID && received.contains($0.email.lowercased()) }) {
                return match
            }
            let ofAccount = senders.filter { $0.accountID == source.threadKey.accountID }
            if let account = ofAccount.first(where: { !$0.isAlias }) ?? ofAccount.first { return account }
        }
        return preferred.flatMap { wanted in senders.first { $0.id == wanted.id } } ?? senders[0]
    }

    public var accountID: AccountID { from.accountID }
    public var now: Date { clock() }

    // MARK: Signature

    public var availableSignatures: [ComposerSignature] { signatures[from.accountID] ?? [] }

    public var selectedSignature: ComposerSignature? {
        availableSignatures.first { $0.id == selectedSignatureID }
    }

    private func defaultSignatureID(for account: AccountID) -> String? {
        defaultSignatures[account] ?? signatures[account]?.first?.id
    }

    /// The user picked a signature (or "None"); from here on switching accounts keeps it.
    public func chooseSignature(_ id: String?) {
        guard id != selectedSignatureID else { return }
        selectedSignatureID = id
        signatureIsAutomatic = false
        signatureRevision += 1
        markEdited()
    }

    // MARK: Recipients

    public func addRecipient(_ address: EmailAddress, to field: RecipientField) {
        switch field {
        case .to: if !to.contains(where: { $0.id == address.id }) { to.append(address) }
        case .cc: if !cc.contains(where: { $0.id == address.id }) { cc.append(address) }
        case .bcc: if !bcc.contains(where: { $0.id == address.id }) { bcc.append(address) }
        }
    }

    public func removeRecipient(_ address: EmailAddress, from field: RecipientField) {
        switch field {
        case .to: to.removeAll { $0.id == address.id }
        case .cc: cc.removeAll { $0.id == address.id }
        case .bcc: bcc.removeAll { $0.id == address.id }
        }
    }

    public enum RecipientField: Hashable, Sendable {
        case to, cc, bcc
    }

    // MARK: Attachments

    public func addAttachment(_ attachment: ComposerAttachment) {
        attachments.append(attachment)
        markEdited()
    }

    public func removeAttachment(id: String) {
        attachments.removeAll { $0.id == id }
        onIntent(.removeAttachment(draftID: self.id, attachmentID: id))
        markEdited()
    }

    public var attachmentSummary: String {
        let total = attachments.reduce(0) { $0 + $1.byteCount }
        return "\(attachments.count) file\(attachments.count == 1 ? "" : "s"), \(ConversationFormatting.size(total))"
    }

    // MARK: Templates

    /// Applies a template: the subject (when empty and the template has one) and the body, with the variables replaced.
    /// The body is inserted by the editor; the returned text is what to insert.
    public func applyTemplate(_ template: ComposerTemplate) -> (subject: String?, html: String) {
        self.template = template
        let context = ComposerTemplates.Context(
            recipient: to.first, from: from.address, parentSubject: source?.subject, now: now, calendar: calendar
        )
        let newSubject = template.subject.map { ComposerTemplates.expand($0, context: context) }
        if let newSubject, subject.trimmingCharacters(in: .whitespaces).isEmpty { subject = newSubject }
        markEdited()
        return (newSubject, ComposerTemplates.expand(template.bodyHTML, context: context, html: true))
    }

    // MARK: Schedule

    public enum ScheduleError: Error, Equatable {
        case tooSoon
    }

    /// Sets "Send Later"; `nil` goes back to sending now. A time closer than a minute is refused.
    public func setSchedule(_ date: Date?) throws {
        if let date, date.timeIntervalSince(now) < 60 { throw ScheduleError.tooSoon }
        schedule = date
        markEdited()
    }

    public var sendLaterPresets: [SendLaterPreset] { SendLaterPreset.presets(now: now, calendar: calendar) }

    // MARK: Validation and sending

    public var blocker: SendBlocker? {
        if isSending { return .alreadySending }
        if to.isEmpty && cc.isEmpty && bcc.isEmpty { return .noRecipients }
        if let bad = (to + cc + bcc).first(where: { !$0.isValid }) { return .invalidAddress(bad.email) }
        return nil
    }

    public var warnings: [SendWarning] {
        var result: [SendWarning] = []
        if subject.trimmingCharacters(in: .whitespaces).isEmpty { result.append(.emptySubject) }
        if bodyIsEmpty && attachments.isEmpty { result.append(.emptyBody) }
        return result
    }

    public var canSend: Bool { blocker == nil }

    /// "Send from Atelier" (or "Send Later" when scheduled).
    public var sendTitle: String { schedule == nil ? "Send from \(from.accountName)" : "Schedule from \(from.accountName)" }

    /// The message to send, from the serialized editor HTML. `nil` when it cannot be sent yet.
    public func makeOutgoing(html: String, plainText: String) -> OutgoingDraft? {
        guard canSend else { return nil }
        return outgoing(html: html, plainText: plainText)
    }

    private func outgoing(html: String, plainText: String) -> OutgoingDraft {
        OutgoingDraft(
            draftID: id, from: from, to: to, cc: cc, bcc: bcc, subject: subject, html: html, plainText: plainText,
            attachments: attachments, signatureID: selectedSignatureID, mode: mode, inReplyTo: source?.threadKey,
            inReplyToMessageID: source?.messageID, scheduledAt: schedule
        )
    }

    /// The message as it is now, for "Undo" after Discard: unlike `makeOutgoing` it never refuses.
    public func snapshot(html: String, plainText: String) -> OutgoingDraft { outgoing(html: html, plainText: plainText) }

    public func requestSave(html: String, plainText: String) {
        bodyHTML = html
        draftState = .saving
        onIntent(.saveDraft(outgoing(html: html, plainText: plainText)))
    }

    /// The editor reports an edit (the draft is stale) and whether the body is empty.
    public func bodyEdited() { markEdited() }

    /// "Other address…": an address the user types becomes a sender of the current account (an alias) and is selected.
    @discardableResult
    public func useOtherAddress(_ email: String, name: String? = nil) -> Bool {
        let address = email.trimmingCharacters(in: .whitespaces)
        guard EmailAddress.isValid(address) else { return false }
        if let existing = senders.first(where: { $0.accountID == from.accountID && $0.email.lowercased() == address.lowercased() }) {
            from = existing
            return true
        }
        let sender = ComposerSender(accountID: from.accountID, accountName: from.accountName, name: name ?? from.name, email: address, isAlias: true)
        senders.append(sender)
        from = sender
        return true
    }

    /// Reopens a message that was queued and taken back (undo send): the same recipients, subject, body and files.
    public func restore(_ draft: OutgoingDraft) {
        if let sender = senders.first(where: { $0.id == draft.from.id }) { from = sender }
        to = draft.to
        cc = draft.cc
        bcc = draft.bcc
        showsCc = !draft.cc.isEmpty
        showsBcc = !draft.bcc.isEmpty
        subject = draft.subject
        bodyHTML = draft.html
        bodyIsEmpty = draft.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        attachments = draft.attachments
        selectedSignatureID = draft.signatureID
        signatureIsAutomatic = false
        schedule = nil
        isSending = false
        isRestored = true
        draftState = .unsaved
    }

    public func draftSaved(at date: Date) { draftState = .saved(date) }
    public func draftSaveFailed() { draftState = .failed }

    /// "Draft saved just now" in the panel, "Draft saved" in the window; empty while nothing was saved.
    public func draftStatusText(short: Bool = false) -> String {
        switch draftState {
        case .unsaved: ""
        case .saving: "Saving…"
        case .failed: "Couldn’t save the draft"
        case let .saved(date):
            short || now.timeIntervalSince(date) > 60 ? "Draft saved" : "Draft saved just now"
        }
    }

    private func markEdited() {
        if case .saved = draftState { draftState = .unsaved }
        if draftState == .failed { draftState = .unsaved }
    }

    /// Nothing worth keeping: no recipient, subject, text or attachment.
    public var isBlank: Bool { to.isEmpty && cc.isEmpty && bcc.isEmpty && subject.isEmpty && bodyIsEmpty && attachments.isEmpty }

    // MARK: Draft row

    /// The row that goes on top of the thread list while the message is open (the real list comes with SW-33b).
    public func draftRow(snippet: String = "") -> ThreadRow {
        let target = to.first.map { "To \($0.displayName)" } ?? "New message"
        return ThreadRow(
            key: ThreadKey(accountID: from.accountID, threadID: "draft-\(id.uuidString)"), senderName: target,
            subject: subject.isEmpty ? "(no subject)" : subject, snippet: snippet, date: now, hasAttachment: !attachments.isEmpty, isDraft: true
        )
    }

    // MARK: AI

    public func aiDidStart() { isAIWriting = true }
    public func aiDidFinish() { isAIWriting = false }
}
