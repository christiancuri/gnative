import Foundation
import GNCore

public enum AIAvailability: Hashable, Sendable {
    case ready
    /// No provider chosen yet: the button opens Settings, AI.
    case notConfigured
}

public struct AIDraftRequest: Hashable, Sendable {
    public var prompt: String
    public var subject: String
    public var recipients: [EmailAddress]
    /// The message being answered, as plain text, when there is one.
    public var replyContext: String?
    public var senderName: String

    public init(prompt: String, subject: String = "", recipients: [EmailAddress] = [], replyContext: String? = nil, senderName: String = "") {
        self.prompt = prompt
        self.subject = subject
        self.recipients = recipients
        self.replyContext = replyContext
        self.senderName = senderName
    }
}

/// The account that fits a prompt and who it is for ("From Nodo picked for Tomás").
public struct AISenderPick: Hashable, Sendable {
    public var sender: ComposerSender
    public var recipientName: String?

    public init(sender: ComposerSender, recipientName: String?) {
        self.sender = sender
        self.recipientName = recipientName
    }
}

/// What "Draft with AI" and the AI Home need. The real implementation (GNAI) arrives with SW-33b; the app has a fake
/// that streams.
public protocol AIComposeService: Sendable {
    func availability() async -> AIAvailability
    /// Streams the draft text in pieces; cancelling the task stops it.
    func draft(_ request: AIDraftRequest) -> AsyncThrowingStream<String, any Error>
    func pickSender(for prompt: String, among senders: [ComposerSender]) async -> AISenderPick?
}
