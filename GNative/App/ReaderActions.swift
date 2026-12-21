import AppKit
import Foundation
import GNAI
import GNAppCore
import GNCore
import GNDesign
import GNWeb

/// What the reader's intents do with real data: thread actions, attachments, unsubscribe, the sign-in code, replies and the AI.
@MainActor
struct ReaderActions {
    let model: MainWindowModel
    let composer: ComposerHub?

    /// Returns `true` when the intent was handled here.
    func handle(_ intent: ConversationIntent, conversation: ConversationViewModel) -> Bool {
        switch intent {
        case let .setStarred(key, _, starred):
            model.perform(starred ? .star : .unstar, on: [key])
        case let .markUnreadFromHere(key, _):
            model.perform(.markUnread, on: [key])
        case let .trashMessage(key, _):
            if (conversation.content?.messages.count ?? 0) <= 1 {
                model.perform(.trash, on: [key])
            } else {
                inform("Trashing one message of a conversation isn’t available yet.", account: key.accountID)
            }
        case let .openAttachment(key, messageID, attachmentID):
            Task { await open(key, messageID: messageID, partID: attachmentID) }
        case let .saveAttachment(key, messageID, attachmentID):
            Task { await save(key, messageID: messageID, partID: attachmentID) }
        case let .downloadAttachments(key, messageID):
            Task { await saveAll(key, messageID: messageID, conversation: conversation) }
        case let .unsubscribe(key, messageID):
            Task { await unsubscribe(key, messageID: messageID, conversation: conversation) }
        case let .copyCode(code):
            CodeClipboard.copy(code, clearAfter: PreferencesStorage().loadApp().general.clearClipboardAfterCode)
            // Copying the code is an explicit read, whatever the "Mark as read" delay says.
            if let key = conversation.currentKey { model.perform(.markRead, on: [key]) }
        case let .openSignInLink(key, url):
            NSWorkspace.shared.open(url)
            model.perform(.markRead, on: [key])
        case let .summarize(key):
            Task { await summarize(key, conversation: conversation) }
        case let .sendReply(_, text, from):
            guard model.services != nil, let composer else { return false }
            Task {
                let sent = await composer.sendQuickReply(text, from: from, conversation: conversation)
                conversation.replyDidFinish(success: sent)
            }
        default:
            return handleOriginal(intent, conversation: conversation)
        }
        return true
    }

    /// Show Original and Print of a message.
    private func handleOriginal(_ intent: ConversationIntent, conversation: ConversationViewModel) -> Bool {
        switch intent {
        case let .showOriginal(key, messageID):
            model.openRawSource(RawSourceID(key: key, messageID: messageID, subject: conversation.content?.subject ?? ""))
        case .printMessage:
            if let content = conversation.content { ConversationPrinter.print(content) }
        default:
            return false
        }
        return true
    }

    private func inform(_ message: String, account: AccountID?) {
        model.toasts.show(ToastRequest(kind: .info, message: message, accountID: account, duration: 4))
    }

    // MARK: Attachments

    private func data(_ key: ThreadKey, messageID: String, partID: String) async -> (name: String, data: Data)? {
        guard let services = model.services,
              let message = try? await services.mailStore.message(accountID: key.accountID, id: messageID),
              let attachment = message.attachments.first(where: { $0.partID == partID }), let id = attachment.attachmentID,
              let bytes = try? await services.attachmentData(account: key.accountID, messageID: messageID, partID: partID, attachmentID: id) else { return nil }
        return (attachment.filename, bytes)
    }

    private func open(_ key: ThreadKey, messageID: String, partID: String) async {
        guard let file = await data(key, messageID: messageID, partID: partID) else {
            return inform("Couldn’t download the attachment.", account: key.accountID)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gn-attachments/\(UUID().uuidString)", isDirectory: true)
        let url = folder.appendingPathComponent(Self.safeName(file.name))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try file.data.write(to: url)
            NSWorkspace.shared.open(url)
        } catch {
            inform("Couldn’t open the attachment.", account: key.accountID)
        }
    }

    private func save(_ key: ThreadKey, messageID: String, partID: String) async {
        guard let file = await data(key, messageID: messageID, partID: partID) else {
            return inform("Couldn’t download the attachment.", account: key.accountID)
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Self.safeName(file.name)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try file.data.write(to: url) } catch { inform("Couldn’t save the attachment.", account: key.accountID) }
    }

    private func saveAll(_ key: ThreadKey, messageID: String, conversation: ConversationViewModel) async {
        guard let message = conversation.message(messageID) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        var saved = 0
        for attachment in message.attachments {
            guard let file = await data(key, messageID: messageID, partID: attachment.id) else { continue }
            let url = Self.unusedURL(folder.appendingPathComponent(Self.safeName(file.name)))
            if (try? file.data.write(to: url)) != nil { saved += 1 }
        }
        let total = message.attachments.count
        inform(saved == total ? "Saved \(saved) file\(saved == 1 ? "" : "s")." : "Saved \(saved) of \(total) files.", account: key.accountID)
    }

    /// A file name that cannot leave its folder.
    static func safeName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return trimmed.isEmpty ? "attachment" : trimmed
    }

    private static func unusedURL(_ url: URL) -> URL {
        var candidate = url
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = url.deletingPathExtension().lastPathComponent
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(base) \(index)").appendingPathExtension(url.pathExtension)
            index += 1
        }
        return candidate
    }

    // MARK: Unsubscribe

    private func unsubscribe(_ key: ThreadKey, messageID: String, conversation: ConversationViewModel) async {
        guard let option = conversation.message(messageID)?.unsubscribe else { return }
        switch option {
        case let .oneClick(url):
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("List-Unsubscribe=One-Click".utf8)
            request.timeoutInterval = 20
            let status = (try? await URLSession.shared.data(for: request).1 as? HTTPURLResponse)?.statusCode ?? 0
            inform((200..<300).contains(status) ? "Unsubscribed." : "Couldn’t unsubscribe.", account: key.accountID)
        case let .web(url):
            NSWorkspace.shared.open(url)
        case let .mailto(address, _):
            composer?.compose(to: [EmailAddress(email: address)])
        }
    }

    // MARK: AI

    /// The conversation as text for the AI: the last messages, newest last, limited in size.
    static func transcript(_ content: ConversationContent) -> String {
        let lines = content.messages.suffix(8).map { message in
            "From: \(message.sender.displayName)\n\(String(message.plainText.prefix(3_000)))"
        }
        return "Subject: \(content.subject)\n\n" + lines.joined(separator: "\n\n---\n\n")
    }

    private func summarize(_ key: ThreadKey, conversation: ConversationViewModel) async {
        guard let content = conversation.content, content.key == key, let assistant = model.assistant else { return }
        conversation.setSummary(.loading)
        let outcome = await assistant.summary(of: Self.transcript(content)) { _ in }
        guard conversation.content?.key == key else { return }
        switch outcome {
        case let .text(text): conversation.setSummary(.text(text))
        case .notConfigured: conversation.setSummary(.needsSetup)
        case .failed: conversation.setSummary(.failed)
        }
    }
}
