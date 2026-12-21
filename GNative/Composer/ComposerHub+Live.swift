import Foundation
import GNAppCore
import GNCore
import GNMime
import GNWeb

extension ComposerHub {
    /// The composer the Edit, Format and View menus act on: the panel, or the only message window.
    var activeComposer: ComposerModel? { panel ?? (windows.count == 1 ? windows.values.first : nil) }

    /// A folder for files the composer attaches on its own (the original attachments, a forwarded message).
    private static func scratchFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("gn-compose/\(UUID().uuidString)", isDirectory: true)
    }

    /// Forward as Attachment: an empty message with the original (`.eml`, `message/rfc822`) attached; the body keeps only the signature.
    func forwardAsAttachment(_ source: ReplySource) {
        guard let services else { return }
        Task {
            guard let raw = try? await services.rawMessage(account: source.threadKey.accountID, messageID: source.messageID) else {
                let account = source.threadKey.accountID
                main.toasts.show(ToastRequest(kind: .failure, message: "Couldn’t download the message to forward.", accountID: account, duration: 5))
                return
            }
            let folder = Self.scratchFolder()
            let url = folder.appendingPathComponent(Compose.emlFilename(source.subject))
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try raw.write(to: url)
            } catch { return }
            compose(mode: .forward, source: source)
            guard let model = panel else { return }
            model.bodyHTML = "<div><br></div>"
            session(for: model).attach([url])
        }
    }

    /// Attaches the files of the message being answered or forwarded (Gmail's "Include original attachments").
    func attachOriginals(to model: ComposerModel) {
        guard let services, let source = model.source else { return }
        Task {
            let account = source.threadKey.accountID
            guard let message = try? await services.mailStore.message(accountID: account, id: source.messageID) else { return }
            let have = Set(model.attachments.map(\.filename))
            let folder = Self.scratchFolder()
            var urls: [URL] = []
            for attachment in message.attachments where !attachment.isInline && !attachment.filename.isEmpty && !have.contains(attachment.filename) {
                guard let id = attachment.attachmentID,
                      let data = try? await services.attachmentData(
                          account: account, messageID: message.id, partID: attachment.partID, attachmentID: id
                      ) else { continue }
                let url = folder.appendingPathComponent(ReaderActions.safeName(attachment.filename))
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try data.write(to: url)
                    urls.append(url)
                } catch { continue }
            }
            if !urls.isEmpty { session(for: model).attach(urls) }
        }
    }

    /// The name drafts are signed with when no sender was picked.
    var defaultSenderName: String {
        services == nil ? FixtureComposer.userName : senders.first?.name ?? ""
    }

    /// The signature each account uses for this kind of message (Settings › Accounts › Signatures).
    func defaultSignatures(for mode: ComposerMode) -> [AccountID: String] {
        var result: [AccountID: String] = [:]
        for account in main.accounts {
            let prefs = preferences?.account(account.id)
            if let id = mode.isReply ? prefs?.replySignatureID : prefs?.newMessageSignatureID { result[account.id] = id }
        }
        return result
    }

    /// Senders (with aliases), signatures and templates, read from the store and Gmail's `sendAs`.
    func refreshLibrary() async {
        guard let services else { return }
        var senders: [ComposerSender] = []
        for account in await services.orderedAccounts() {
            for address in await services.senderAddresses(for: account.id) {
                let name = address.name ?? account.name
                senders.append(ComposerSender(accountID: account.id, accountName: account.name, name: name, email: address.email, isAlias: address.isAlias))
            }
        }
        liveSenders = senders
        let stored = (try? await services.mailStore.signatures()) ?? []
        let signatures = stored.map { ComposerSignature(id: $0.id, name: $0.name, html: $0.bodyHTML) }
        // Signatures are shared by every account (one library); the map is keyed by account because the composer asks per sender.
        liveSignatures = Dictionary(senders.map { ($0.accountID, signatures) }, uniquingKeysWith: { first, _ in first })
        liveTemplates = ((try? await services.mailStore.templates()) ?? []).map {
            ComposerTemplate(id: $0.id, name: $0.name, subject: $0.subject, bodyHTML: $0.bodyHTML)
        }
    }
}
