import Foundation
import GNAI
import GNCore
import GNWeb

/// "Draft with AI", the AI Home and the account choice, over GNAI. The provider comes from Settings › AI at each use (so a change
/// there counts at once). With AI off or no key, `availability()` is `.notConfigured` and nothing is sent anywhere.
struct LiveAIComposeService: AIComposeService {
    let preferences: @MainActor @Sendable () -> AIPreferences
    var keys: any APIKeyStore = KeychainAPIKeyStore()

    func assistant() async -> (assistant: AIAssistant, preferences: AIPreferences) {
        let prefs = await preferences()
        guard prefs.enabled, let provider = try? await AIProviderFactory.make(Self.choice(prefs), keys: keys) else {
            return (AIAssistant(provider: nil), prefs)
        }
        return (AIAssistant(provider: provider), prefs)
    }

    static func choice(_ prefs: AIPreferences) -> AIProviderChoice {
        let model = prefs.model.isEmpty ? nil : prefs.model
        switch prefs.provider {
        case .anthropic: return .anthropic(model: model, shortModel: nil)
        case .openai: return .openAI(model: model, shortModel: nil)
        case .openAICompatible: return .openAICompatible(baseURL: prefs.compatibleBaseURL, model: prefs.model)
        case .claudeCode: return .claudeCLI(model: model, shortModel: nil)
        case .codex: return .codexCLI(model: model)
        case .google, .localAgent: return .none
        }
    }

    func availability() async -> AIAvailability {
        await assistant().assistant.isConfigured ? .ready : .notConfigured
    }

    func draft(_ request: AIDraftRequest) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (assistant, prefs) = await self.assistant()
                    let writing = prefs.writingInstructions.isEmpty ? nil : prefs.writingInstructions
                    let stream = try assistant.draft(instruction: request.prompt, context: request.replyContext, writingInstructions: writing)
                    var text = ""
                    var emitted = 0
                    for try await chunk in stream {
                        guard case let .text(piece) = chunk else { continue }
                        text += piece
                        // The model may open with "SUBJECT: …"; only the body goes into the message.
                        let body = AITasks.parseDraft(text, request: request.prompt).body
                        if body.count > emitted {
                            continuation.yield(String(body.dropFirst(emitted)))
                            emitted = body.count
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func pickSender(for prompt: String, among senders: [ComposerSender]) async -> AISenderPick? {
        guard !senders.isEmpty else { return nil }
        let name = Self.recipientName(in: prompt)
        let (assistant, _) = await self.assistant()
        let chosen = await assistant.chooseSender(accounts: senders.map(\.email), to: [], subject: prompt)
        guard let sender = senders.first(where: { $0.email.caseInsensitiveCompare(chosen ?? "") == .orderedSame }) else { return nil }
        return AISenderPick(sender: sender, recipientName: name)
    }

    /// Three quick replies, or three more when `previous` holds the ones already shown. Empty without a provider.
    func suggestions(thread: String, previous: [String]) async -> [String] {
        let (assistant, prefs) = await self.assistant()
        guard assistant.isConfigured else { return [] }
        let writing = prefs.writingInstructions.isEmpty ? nil : prefs.writingInstructions
        if previous.isEmpty { return (try? await assistant.suggestReplies(thread: thread, writingInstructions: writing)) ?? [] }
        return (try? await assistant.moreIdeas(thread: thread, previous: previous, writingInstructions: writing)) ?? []
    }

    enum SummaryOutcome: Equatable {
        case text(String)
        case notConfigured
        case failed
    }

    /// The summary of a conversation (with highlight markers; `AITasks.splitHighlights` reads them).
    func summary(of text: String, onText: @MainActor @Sendable (String) -> Void) async -> SummaryOutcome {
        let (assistant, _) = await self.assistant()
        guard assistant.isConfigured else { return .notConfigured }
        do {
            var result = ""
            for try await chunk in try assistant.summarize(text) {
                guard case let .text(piece) = chunk else { continue }
                result += piece
                await onText(result)
            }
            return result.isEmpty ? .failed : .text(result)
        } catch {
            return .failed
        }
    }

    /// "Write to Tomás about …" → "Tomás": the first capitalised word after "to" or "for".
    static func recipientName(in prompt: String) -> String? {
        guard let match = prompt.firstMatch(of: /(?i:\b(?:to|for|para)\s+)(\p{Lu}[\p{L}'’-]+)/) else { return nil }
        return String(match.1)
    }
}
