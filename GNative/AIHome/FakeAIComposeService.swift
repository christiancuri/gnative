import Foundation
import GNCore
import GNWeb

/// The AI service of the app until SW-33b plugs the real one (GNAI): it streams a canned draft word by word, so every
/// state of the UI can be exercised with fictional data. `availability` and `delay` are injectable for tests and captures.
struct FakeAIComposeService: AIComposeService {
    var state: AIAvailability = .ready
    var delay: Duration = .milliseconds(35)
    /// Every stream fails (to show the error state).
    var fails = false
    /// Silence before the first word (to show the "Writing…" placeholder).
    var startDelay: Duration = .zero
    /// Which fixture recipient a name in the prompt points to.
    var people: [(name: String, address: EmailAddress, account: String)] = [
        ("Tomás", EmailAddress(name: "Tomás Reis", email: "tomas@nodo.example"), "Nodo"),
        ("Marta", EmailAddress(name: "Marta Lins", email: "marta@prado.example"), "Atelier"),
        ("Ana", EmailAddress(name: "Ana Moreira", email: "ana@nodo.example"), "Nodo"),
    ]

    func availability() async -> AIAvailability { state }

    func pickSender(for prompt: String, among senders: [ComposerSender]) async -> AISenderPick? {
        guard let person = people.first(where: { prompt.localizedCaseInsensitiveContains($0.name) }) else {
            return senders.first.map { AISenderPick(sender: $0, recipientName: nil) }
        }
        let sender = senders.first { $0.accountName == person.account && !$0.isAlias } ?? senders.first
        return sender.map { AISenderPick(sender: $0, recipientName: person.name) }
    }

    func draft(_ request: AIDraftRequest) -> AsyncThrowingStream<String, any Error> {
        stream(Self.text(for: request))
    }

    func refine(_ request: AIRefineRequest) -> AsyncThrowingStream<String, any Error> {
        let text = Self.rewrite(request)
        return stream(text)
    }

    private func stream(_ text: String) -> AsyncThrowingStream<String, any Error> {
        let delay = delay
        let fails = fails
        let startDelay = startDelay
        return AsyncThrowingStream { continuation in
            let task = Task {
                if startDelay > .zero { try? await Task.sleep(for: startDelay) }
                if fails {
                    if delay > .zero { try? await Task.sleep(for: delay) }
                    continuation.finish(throwing: AIComposeError.failed)
                    return
                }
                var first = true
                for word in text.split(separator: " ", omittingEmptySubsequences: false) {
                    if Task.isCancelled { break }
                    continuation.yield(first ? String(word) : " " + word)
                    first = false
                    if delay > .zero { try? await Task.sleep(for: delay) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A deterministic rewrite for each quick action; a free-form change adds its own line.
    static func rewrite(_ request: AIRefineRequest) -> String {
        let text = request.text
        let instruction = request.instruction
        func has(_ action: AIRefineAction) -> Bool { instruction == action.instruction }
        if has(.shorter) {
            let paragraphs = text.components(separatedBy: "\n\n")
            return paragraphs.count > 2 ? [paragraphs[0], paragraphs[paragraphs.count - 1]].joined(separator: "\n\n") : text
        }
        if has(.longer) {
            var paragraphs = text.components(separatedBy: "\n\n")
            paragraphs.insert("I wanted to give you a bit more context so nothing is left open on your side.", at: min(1, paragraphs.count))
            return paragraphs.joined(separator: "\n\n")
        }
        if has(.moreFormal) {
            return text.replacingOccurrences(of: "Hi ", with: "Dear ").replacingOccurrences(of: "Best,", with: "Kind regards,")
        }
        if has(.moreCasual) {
            return text.replacingOccurrences(of: "Dear ", with: "Hey ").replacingOccurrences(of: "Best,", with: "Cheers,")
        }
        if has(.polish) { return text.replacingOccurrences(of: "Thanks for the note.", with: "Thank you for your note.") }
        if has(.fixGrammar) { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let note = instruction.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var paragraphs = text.components(separatedBy: "\n\n")
        paragraphs.insert("\(note.prefix(1).uppercased() + note.dropFirst()).", at: min(1, paragraphs.count))
        return paragraphs.joined(separator: "\n\n")
    }

    static func text(for request: AIDraftRequest) -> String {
        let name = request.recipients.first?.firstName
            ?? ["Tomás", "Marta", "Ana"].first { request.prompt.localizedCaseInsensitiveContains($0) } ?? "there"
        var ask = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if ask.isEmpty { ask = "I’ll look into it and get back to you shortly" }
        let sender = request.senderName.isEmpty ? "Lia" : (request.senderName.split(separator: " ").first.map(String.init) ?? "Lia")
        if let context = request.replyContext, !context.isEmpty {
            return "Hi \(name),\n\nThanks for the note. \(ask.prefix(1).uppercased() + ask.dropFirst()).\n\nBest,\n\(sender)"
        }
        return "Hi \(name),\n\n\(ask.prefix(1).uppercased() + ask.dropFirst()). Let me know if that works for you.\n\nBest,\n\(sender)"
    }
}
