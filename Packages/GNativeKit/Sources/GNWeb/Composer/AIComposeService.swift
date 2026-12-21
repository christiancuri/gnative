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
    /// The message being answered, as plain text, when there is one (replies only).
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

/// A quick change offered after a draft is inserted (the "Polish" chip and the ⋯ menu).
public enum AIRefineAction: String, CaseIterable, Hashable, Sendable {
    case polish, shorter, longer, moreFormal, moreCasual, fixGrammar

    public var title: String {
        switch self {
        case .polish: "Polish"
        case .shorter: "Shorter"
        case .longer: "Longer"
        case .moreFormal: "More formal"
        case .moreCasual: "More casual"
        case .fixGrammar: "Fix grammar"
        }
    }

    /// What the model is asked to do.
    public var instruction: String {
        switch self {
        case .polish: "Polish the draft: improve clarity, flow and tone, and keep it about the same length."
        case .shorter: "Make the draft shorter and more direct. Keep every important point."
        case .longer: "Make the draft longer and a little more detailed. Do not invent facts."
        case .moreFormal: "Make the draft more formal and professional."
        case .moreCasual: "Make the draft more casual and friendly."
        case .fixGrammar: "Fix grammar, spelling and punctuation only. Keep the wording otherwise."
        }
    }

    /// The actions of the ⋯ menu (Polish has its own chip).
    public static var menu: [AIRefineAction] { [.shorter, .longer, .moreFormal, .moreCasual, .fixGrammar] }
}

/// "Describe your change": rewrite the text already in the body.
public struct AIRefineRequest: Hashable, Sendable {
    /// The user's current text (plain, with line breaks); the signature and the quote are not part of it.
    public var text: String
    public var instruction: String
    /// The message being answered, as plain text, when there is one.
    public var replyContext: String?
    public var senderName: String

    public init(text: String, instruction: String, replyContext: String? = nil, senderName: String = "") {
        self.text = text
        self.instruction = instruction
        self.replyContext = replyContext
        self.senderName = senderName
    }
}

/// How an AI stream ends badly. Nothing here carries e-mail text or provider output.
public enum AIComposeError: Error, Hashable, Sendable {
    /// No provider is set up (or it went away): the composer shows "Set up AI…".
    case notConfigured
    case failed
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
    /// Streams the draft text in pieces; cancelling the task stops it. An empty `prompt` with a `replyContext` means "write a
    /// suitable reply". Fails with `AIComposeError`.
    func draft(_ request: AIDraftRequest) -> AsyncThrowingStream<String, any Error>
    /// Streams the rewritten text of `request.text`, in pieces.
    func refine(_ request: AIRefineRequest) -> AsyncThrowingStream<String, any Error>
    func pickSender(for prompt: String, among senders: [ComposerSender]) async -> AISenderPick?
}
