import Foundation
import GNAppCore
import GNAvatar
import GNCore
import GNMime
import GNStore
import GNWeb

/// Builds the reader's `ConversationContent` from the store: the sync keeps Gmail's `full` message, GNMime reads it, and what the
/// reader shows (quoted text, unsubscribe, sign-in code, attachments, avatars) is decided here, never in the view.
struct LiveConversationProvider: ConversationProviding {
    enum Failure: Error { case notFound }

    /// Inline images larger than this are not fetched for the page (they load when the user opens the attachment).
    static let maxInlineBytes = 4_000_000
    /// Image attachments up to this size get a thumbnail.
    static let maxPreviewBytes = 2_500_000

    let services: AppServices
    var avatars: AvatarResolver? = LiveConversationProvider.sharedAvatars

    static let sharedAvatars: AvatarResolver? = {
        let files = FileManager.default
        guard let base = try? files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return AvatarResolver(directory: base.appendingPathComponent("gnative/avatars", isDirectory: true))
    }()

    func conversation(for key: ThreadKey) async throws -> ConversationContent {
        let store = services.mailStore
        // Pages download headers and snippets only; the bodies of a conversation come when it is opened.
        await services.ensureFullThread(account: key.accountID, threadID: key.threadID)
        let stored = try await store.messages(accountID: key.accountID, threadID: key.threadID)
        guard !stored.isEmpty, let account = await services.account(key.accountID) else { throw Failure.notFound }
        let thread = try await store.thread(accountID: key.accountID, id: key.threadID)
        let labels = (try? await store.labels(accountID: key.accountID)) ?? []
        let snooze = try? await store.snooze(accountID: key.accountID, threadID: key.threadID)
        let me = account.email.lowercased()

        var messages: [ConversationMessage] = []
        for message in stored {
            messages.append(await build(message, account: account.id, me: me))
        }
        let labelIDs = Set(thread?.labelIDs ?? stored.flatMap(\.labelIDs))
        let chips = labels.filter { $0.kind == .user && labelIDs.contains($0.id) }
            .map { ConversationChip(id: $0.id, title: $0.name, colorHex: $0.colorBackground) }
        return ConversationContent(
            key: key, subject: thread?.subject ?? stored.last?.subject ?? "", accountName: account.name,
            mailbox: Self.mailboxName(labelIDs), labelIDs: labelIDs, labels: chips, messages: messages, snoozedUntil: snooze?.until,
            meName: account.name, meEmail: account.email
        )
    }

    private func build(_ message: Message, account: AccountID, me: String) async -> ConversationMessage {
        let content = await services.messageContent(account: account, messageID: message.id)
        let html = content?.html
        let plain = content?.plainText ?? HTMLText.decodeSnippet(message.snippet)
        let htmlSplit = html.map(QuoteDetector.splitHTML)
        let textSplit = (html == nil && content?.text != nil) ? QuoteDetector.splitText(plain) : nil
        let inline = await inlineResources(of: content, html: html, account: account, messageID: message.id)
        let attachments = await attachmentList(message, account: account)
        let unsubscribe = content.flatMap { Unsubscribe.parse($0.headers) }.flatMap(Self.map)
        let found = content?.loginCode
            ?? LoginCodeDetector.detect(subject: message.subject, text: plain, sender: message.from?.email)
        let sender = Self.participant(message.from, me: me)
        let isDraft = message.labelIDs.contains(SystemLabel.draft)
        // A draft shows only what the user wrote, never the quoted original; empty when there is none.
        let draftText = html.map { QuoteDetector.draftText(html: $0).text }
            ?? textSplit?.body.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ConversationMessage(
            id: message.id, sender: sender, to: message.to.map { Self.participant($0, me: me) }, cc: message.cc.map { Self.participant($0, me: me) },
            date: message.dateHeader ?? message.internalDate, html: htmlSplit?.body,
            plainText: textSplit?.body ?? plain, snippet: isDraft ? draftText : HTMLText.decodeSnippet(message.snippet),
            attachments: attachments, inline: inline,
            isStarred: message.labelIDs.contains(SystemLabel.starred), isUnread: message.isUnread, isDraft: isDraft,
            quotedHTML: htmlSplit?.quoted, quotedText: textSplit?.quoted, unsubscribe: unsubscribe, loginCode: found?.code, loginLink: found?.link,
            avatarURL: message.from.flatMap { avatars?.avatar(for: $0.email)?.fileURL }
        )
    }

    private func inlineResources(of content: MessageContent?, html: String?, account: AccountID, messageID: String) async -> [String: InlineResource] {
        guard let content, let html, html.localizedCaseInsensitiveContains("cid:") else { return [:] }
        var result: [String: InlineResource] = [:]
        for image in content.inlineImages where image.size <= Self.maxInlineBytes {
            if let data = await services.inlineImageData(account: account, messageID: messageID, image: image) {
                result[image.contentID] = InlineResource(data: data, mimeType: image.contentType)
            }
        }
        return result
    }

    private func attachmentList(_ message: Message, account: AccountID) async -> [ConversationAttachment] {
        var list: [ConversationAttachment] = []
        for attachment in message.attachments where !attachment.isInline && !attachment.filename.isEmpty {
            var preview: Data?
            if attachment.mimeType.hasPrefix("image/"), attachment.size <= Self.maxPreviewBytes, let id = attachment.attachmentID {
                preview = try? await services.attachmentData(account: account, messageID: message.id, partID: attachment.partID, attachmentID: id)
            }
            list.append(ConversationAttachment(
                id: attachment.partID, filename: attachment.filename, byteCount: attachment.size, mimeType: attachment.mimeType, previewData: preview
            ))
        }
        return list
    }

    static func participant(_ address: EmailAddress?, me: String) -> ConversationParticipant {
        guard let address else { return ConversationParticipant(name: "", email: "") }
        return ConversationParticipant(name: address.name ?? "", email: address.email, isMe: address.email.lowercased() == me)
    }

    static func map(_ value: Unsubscribe) -> ConversationUnsubscribe? {
        if let url = value.oneClick { return .oneClick(url) }
        if let url = value.http { return .web(url) }
        if let mail = value.mailto { return .mailto(address: mail.address, subject: mail.subject) }
        return nil
    }

    static func mailboxName(_ labels: Set<String>) -> String {
        if labels.contains(SystemLabel.trash) { return "Trash" }
        if labels.contains(SystemLabel.spam) { return "Spam" }
        if labels.contains(SystemLabel.inbox) { return "Inbox" }
        if labels.contains(SystemLabel.draft) { return "Drafts" }
        if labels.contains(SystemLabel.sent) { return "Sent" }
        return "All Mail"
    }
}
