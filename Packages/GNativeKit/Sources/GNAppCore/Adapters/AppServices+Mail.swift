import Foundation
import GNCore
import GNGmail
import GNMime
import GNStore

/// What the reader and the composer need from the store and Gmail, behind the account boundary: every call names its account.
extension AppServices {
    /// The parsed message (body, inline images, attachments) from the copy the sync stored. `nil` when it was never downloaded.
    public func messageContent(account: AccountID, messageID: String) async -> MessageContent? {
        guard let data = try? await store.body(accountID: account, messageID: messageID, format: .full) else { return nil }
        return try? MessageReader.parseFull(json: [UInt8](data))
    }

    /// Downloads the bodies of a conversation that the lists showed by headers and snippet only. A failure (offline) leaves the snippets.
    public func ensureFullThread(account: AccountID, threadID: String) async {
        try? await sync(for: account)?.loadFullThread(id: threadID)
    }

    /// The user scrolled or paged a list: every account's background prefetch stays quiet for a few seconds.
    public func noteUserActivity() async {
        for id in await coordinator.accountIDs { await coordinator.sync(for: id)?.noteUserActivity() }
    }

    /// An attachment's bytes: the cached copy, or `attachments.get` (then cached).
    public func attachmentData(account: AccountID, messageID: String, partID: String, attachmentID: String) async throws -> Data {
        if let cached = try? await store.attachmentData(accountID: account, messageID: messageID, partID: partID) { return cached }
        guard let client = clients[account] else { throw AppServicesError.unknownAccount }
        let body = try await client.getAttachment(messageId: messageID, attachmentId: attachmentID)
        let bytes = body.decodedData ?? Data()
        try? await store.storeAttachmentData(accountID: account, messageID: messageID, partID: partID, data: bytes)
        return bytes
    }

    /// Bytes of an image the HTML references with `cid:`.
    public func inlineImageData(account: AccountID, messageID: String, image: InlineImage) async -> Data? {
        switch image.data {
        case let .embedded(bytes): return Data(bytes)
        case let .remote(attachmentID):
            return try? await attachmentData(account: account, messageID: messageID, partID: image.partID, attachmentID: attachmentID)
        }
    }

    /// The message as Gmail sent it (RFC 822 source, `format=raw`): for "Raw Source" and "Forward as Attachment".
    public func rawMessage(account: AccountID, messageID: String) async throws -> Data {
        guard let client = clients[account] else { throw AppServicesError.unknownAccount }
        let message = try await client.getMessage(id: messageID, format: .raw)
        guard let raw = message.raw, let data = MessagePartBody(data: raw).decodedData else { throw AppServicesError.unknownAccount }
        return data
    }

    /// The addresses the account can send from: its own address first, then Gmail's `sendAs` aliases. A failure (offline) leaves
    /// just the account address, so composing never waits for the network.
    public func senderAddresses(for id: AccountID) async -> [SenderAddress] {
        guard let account = account(id) else { return [] }
        var result = [SenderAddress(email: account.email, name: nil, isAlias: false)]
        if let client = clients[id], let aliases = try? await client.listSendAs() {
            for alias in aliases where alias.sendAsEmail.lowercased() != account.email.lowercased() && alias.verificationStatus != "pending" {
                result.append(SenderAddress(email: alias.sendAsEmail, name: alias.displayName, isAlias: true))
            }
        }
        return result
    }
}

/// One address of an account that can be used in From.
public struct SenderAddress: Hashable, Sendable {
    public var email: String
    public var name: String?
    public var isAlias: Bool

    public init(email: String, name: String?, isAlias: Bool) {
        self.email = email
        self.name = name
        self.isAlias = isAlias
    }
}
