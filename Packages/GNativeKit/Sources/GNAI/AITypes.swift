import Foundation

/// What is asked of the AI. It defines the model (short tasks use the small one) and the usual token limit.
public enum AITask: Sendable, Hashable {
    /// E-mail draft (subject and body).
    case draft
    /// Quick reply to a conversation.
    case quickReply
    /// Summary of a message or conversation.
    case summarize
    /// Three short replies, in JSON.
    case suggestReplies
    /// "More ideas": more short replies, different from the ones already shown.
    case moreIdeas
    /// "Compose From: Automatically select best account".
    case chooseSender
    /// Rewrite a draft the user already has ("Polish", "Shorter", a free-form change).
    case refine

    /// Short tasks (summary, suggestions, account choice) use the small model.
    public var isShort: Bool {
        switch self {
        case .draft, .quickReply, .refine: false
        case .summarize, .suggestReplies, .moreIdeas, .chooseSender: true
        }
    }

    /// The usual output token limit of the task.
    public var defaultMaxTokens: Int {
        switch self {
        case .draft, .refine: 1024
        case .quickReply: 512
        case .summarize, .suggestReplies, .moreIdeas: 400
        case .chooseSender: 100
        }
    }
}

/// Author of a request message.
public enum AIRole: String, Sendable {
    case user
    case assistant
}

/// A request message. The content never shows up in descriptions (it may be e-mail text).
public struct AIMessage: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public var role: AIRole
    public var content: String

    public init(role: AIRole, content: String) {
        self.role = role
        self.content = content
    }

    public static func user(_ content: String) -> AIMessage { AIMessage(role: .user, content: content) }
    public static func assistant(_ content: String) -> AIMessage { AIMessage(role: .assistant, content: content) }

    public var description: String { "AIMessage(role: \(role.rawValue), content: <\(content.utf8.count) bytes>)" }
    public var debugDescription: String { description }
}

/// Reasoning effort. Each provider and model accepts a subset (see `ModelCaps`).
public enum Effort: String, Sendable, Hashable, CaseIterable, Comparable {
    /// OpenAI only (`reasoning_effort`).
    case minimal
    case low
    case medium
    case high
    case xhigh
    case max
    /// Codex only.
    case ultra

    public static func < (lhs: Effort, rhs: Effort) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }
}

/// A request to a provider.
public struct AIRequest: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public var task: AITask
    public var system: String
    public var messages: [AIMessage]
    public var maxTokens: Int
    /// Reasoning effort asked for; nil leaves the model default (the field is not even sent). Each provider applies it only if the
    /// model supports it.
    public var effort: Effort?
    /// Asks for fast mode (Anthropic API only, some models; costs double). Ignored where it does not exist.
    public var fast: Bool

    public init(task: AITask, system: String, messages: [AIMessage], maxTokens: Int, effort: Effort? = nil, fast: Bool = false) {
        self.task = task
        self.system = system
        self.messages = messages
        self.maxTokens = maxTokens
        self.effort = effort
        self.fast = fast
    }

    public func withEffort(_ effort: Effort?) -> AIRequest {
        var copy = self
        copy.effort = effort
        return copy
    }

    public func withFast(_ fast: Bool) -> AIRequest {
        var copy = self
        copy.fast = fast
        return copy
    }

    public var description: String {
        "AIRequest(task: \(task), system: <\(system.utf8.count) bytes>, messages: \(messages), maxTokens: \(maxTokens), "
            + "effort: \(effort?.rawValue ?? "nil"), fast: \(fast))"
    }

    public var debugDescription: String { description }
}

/// Which speed served (or should serve) the request.
public enum SpeedReport: Equatable, Sendable {
    /// `usage.speed = "standard"`.
    case standard
    /// `usage.speed = "fast"` (billed double).
    case fast
    /// The fast request got a 429 and was repeated without `speed`; the answer comes in standard mode.
    case fellBackToStandard
}

/// A piece of the streamed answer.
public enum AIChunk: Equatable, Sendable {
    /// New text (incremental; the Codex agent delivers the whole message at once).
    case text(String)
    /// The model that is answering, when the provider says. Comes before the first text.
    case model(String)
    /// The speed that served the request (Anthropic API only). Comes before the first text.
    case speed(SpeedReport)
    /// End of the answer. Always the last item of a successful stream.
    case done
}

/// The stream of an answer. Dropping it (the consumer stops, or its task is cancelled) cancels the call: the connection is
/// closed or the child process is killed.
/// (Swift only offers `AsyncThrowingStream` with an untyped failure; every provider fails with an `AIError`, and `collectText` gives it
/// back typed through `AIError.from`.)
public typealias AIStream = AsyncThrowingStream<AIChunk, any Error>

extension AIStream {
    /// A stream that fails right away with `error`.
    static func failing(_ error: AIError) -> AIStream {
        let (stream, continuation) = AIStream.makeStream()
        continuation.finish(throwing: error)
        return stream
    }
}

/// An AI provider.
public protocol AIProvider: Sendable {
    /// Starts the streamed answer. Nothing happens until the stream is iterated.
    func stream(_ request: AIRequest) -> AIStream

    /// "Test Connection": a minimal call that returns the model that answered.
    func test() async throws(AIError) -> String
}

/// An API key: descriptions and reflection show `<redacted>`.
public struct APIKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let value: String

    public init(_ value: String) { self.value = value }

    /// The key in clear: only to build the header or the Keychain item.
    public func expose() -> String { value }

    public var description: String { "<redacted>" }
    public var debugDescription: String { "APIKey(<redacted>)" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

enum AIProbe {
    /// The minimal request of "Test Connection".
    static func request() -> AIRequest {
        AIRequest(task: .summarize, system: "Reply with the single word: ok", messages: [.user("ping")], maxTokens: 16)
    }

    /// Consumes the minimal request's stream and returns the model reported (or `fallback`).
    static func run(_ stream: AIStream, fallback: String) async throws(AIError) -> String {
        var model: String?
        do {
            for try await chunk in stream {
                if case let .model(name) = chunk { model = name }
            }
        } catch {
            throw AIError.from(error)
        }
        return model ?? fallback
    }
}

/// Joins the text of a stream.
public func collectText(_ stream: AIStream) async throws(AIError) -> String {
    var text = ""
    do {
        for try await chunk in stream {
            if case let .text(piece) = chunk { text += piece }
        }
    } catch {
        throw AIError.from(error)
    }
    return text
}
