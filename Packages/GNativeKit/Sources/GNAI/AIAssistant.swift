import Foundation

/// The assistant the app talks to. **Privacy:** with no configured provider (`provider == nil`) every method that would send e-mail
/// content fails with `notConfigured` before building a request, so nothing leaves the machine; and the key, the user's CLI and the
/// model are chosen only by `AIProviderFactory` from what the user configured.
public struct AIAssistant: Sendable {
    private let provider: (any AIProvider)?

    public init(provider: (any AIProvider)?) { self.provider = provider }

    public var isConfigured: Bool { provider != nil }

    private func configured() throws(AIError) -> any AIProvider {
        guard let provider else { throw .notConfigured("no AI provider is set up") }
        return provider
    }

    /// Draft with AI: streamed text; interpret the accumulated text with `AITasks.parseDraft`.
    public func draft(instruction: String, context: String? = nil, writingInstructions: String? = nil) throws(AIError) -> AIStream {
        let provider = try configured()
        return provider.stream(AITasks.draftRequest(instruction: instruction, context: context, writingInstructions: writingInstructions))
    }

    /// Rewrites the user's draft following a change request (body only), streamed.
    public func refine(text: String, instruction: String, context: String? = nil, writingInstructions: String? = nil) throws(AIError) -> AIStream {
        let provider = try configured()
        return provider.stream(AITasks.refineRequest(text: text, instruction: instruction, context: context, writingInstructions: writingInstructions))
    }

    /// Quick reply to the conversation (body only), streamed.
    public func quickReply(thread: String, instruction: String? = nil, writingInstructions: String? = nil) throws(AIError) -> AIStream {
        let provider = try configured()
        return provider.stream(AITasks.quickReplyRequest(thread: thread, instruction: instruction, writingInstructions: writingInstructions))
    }

    /// Conversation summary, streamed; split the accumulated text with `AITasks.splitHighlights`.
    public func summarize(_ text: String) throws(AIError) -> AIStream {
        try configured().stream(AITasks.summarizeRequest(text))
    }

    /// Three short suggested replies.
    public func suggestReplies(thread: String, writingInstructions: String? = nil) async throws(AIError) -> [String] {
        let provider = try configured()
        let text = try await collectText(provider.stream(AITasks.suggestRepliesRequest(thread: thread, writingInstructions: writingInstructions)))
        return try AITasks.parseReplies(text)
    }

    /// "More ideas": three more replies, different from the ones already shown.
    public func moreIdeas(thread: String, previous: [String], writingInstructions: String? = nil) async throws(AIError) -> [String] {
        let provider = try configured()
        let request = AITasks.moreIdeasRequest(thread: thread, previous: previous, writingInstructions: writingInstructions)
        return try AITasks.parseReplies(try await collectText(provider.stream(request)))
    }

    /// "Compose From: Automatically select best account". First the account the thread was addressed to (no model, no network); only
    /// if none of them is a recipient is the model asked (recipients and subject, never the body). Returns nil when there is nothing
    /// to decide with (no provider, or an answer that is not one of the accounts): the caller falls back to the selected account.
    public func chooseSender(accounts: [String], to: [String], cc: [String] = [], subject: String? = nil) async -> String? {
        if accounts.count <= 1 { return accounts.first }
        if let addressed = AITasks.accountAddressedIn(accounts: accounts, to: to, cc: cc) { return addressed }
        guard let provider else { return nil }
        let context = AITasks.SenderContext(recipients: to + cc, subject: subject)
        let request = AITasks.chooseSenderRequest(accounts: accounts, context: context)
        guard let text = try? await collectText(provider.stream(request)) else { return nil }
        return AITasks.parseSenderChoice(text, accounts: accounts)
    }
}

/// What the user chose in Settings.
public enum AIProviderChoice: Equatable, Sendable {
    /// No AI.
    case none
    case anthropic(model: String?, shortModel: String?)
    case openAI(model: String?, shortModel: String?)
    case openAICompatible(baseURL: String, model: String)
    case claudeCLI(model: String?, shortModel: String?)
    case codexCLI(model: String?)
}

/// Builds the provider of a choice. It returns nil, never a half-configured provider, when the user chose none or the key is missing.
/// How the command-line agents run (Settings › AI › Speed and Effort). Other providers ignore it.
public struct AIAgentOptions: Equatable, Sendable {
    public var fast = false
    public var effort: Effort?

    public init(fast: Bool = false, effort: Effort? = nil) {
        self.fast = fast
        self.effort = effort
    }
}

public enum AIProviderFactory {
    public static let anthropicID = "anthropic"
    public static let openAIID = "openai"
    public static let openAICompatibleID = "openai-compatible"

    public static func make(
        _ choice: AIProviderChoice, keys: any APIKeyStore, search: AgentSearch = .shared, session: URLSession = AISession.make(),
        agent: AIAgentOptions = AIAgentOptions()
    ) async throws(AIError) -> (any AIProvider)? {
        switch choice {
        case .none:
            return nil
        case let .anthropic(model, shortModel):
            return try anthropic(model, shortModel, keys, session)
        case let .openAI(model, shortModel):
            return try openAI(model, shortModel, keys, session)
        case let .openAICompatible(baseURL, model):
            return try OpenAIProvider.compatible(baseURL: baseURL, model: model, apiKey: try keys.load(openAICompatibleID), session: session)
        case let .claudeCLI(model, shortModel):
            guard var provider = await ClaudeAgentProvider.locate(search: search) else { return nil }
            if let model { provider = provider.withModel(model) }
            if let shortModel { provider = provider.withShortModel(shortModel) }
            return provider.withDefaultEffort(agent.effort)
        case let .codexCLI(model):
            guard var provider = await CodexAgentProvider.locate(search: search) else { return nil }
            if let model { provider = provider.withModel(model) }
            return provider.withFast(agent.fast).withDefaultEffort(agent.effort)
        }
    }

    private static func anthropic(
        _ model: String?, _ shortModel: String?, _ keys: any APIKeyStore, _ session: URLSession
    ) throws(AIError) -> (any AIProvider)? {
        guard let key = try keys.load(anthropicID) else { return nil }
        var provider = AnthropicProvider(apiKey: key, session: session)
        if let model { provider = provider.withModel(model) }
        if let shortModel { provider = provider.withShortModel(shortModel) }
        return provider
    }

    private static func openAI(
        _ model: String?, _ shortModel: String?, _ keys: any APIKeyStore, _ session: URLSession
    ) throws(AIError) -> (any AIProvider)? {
        guard let key = try keys.load(openAIID) else { return nil }
        var provider = OpenAIProvider.openAI(apiKey: key, session: session)
        if let model { provider = provider.withModel(model) }
        if let shortModel { provider = provider.withShortModel(shortModel) }
        return provider
    }
}
