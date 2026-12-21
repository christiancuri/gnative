import Foundation
import GNCore
import GNWeb

/// The AI service of the app until SW-33b plugs the real one (GNAI): it streams a canned draft word by word, so every
/// state of the UI can be exercised with fictional data. `availability` and `delay` are injectable for tests and captures.
struct FakeAIComposeService: AIComposeService {
    var state: AIAvailability = .ready
    var delay: Duration = .milliseconds(35)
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
        let text = Self.text(for: request)
        let delay = delay
        return AsyncThrowingStream { continuation in
            let task = Task {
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

    static func text(for request: AIDraftRequest) -> String {
        let name = request.recipients.first?.firstName
            ?? ["Tomás", "Marta", "Ana"].first { request.prompt.localizedCaseInsensitiveContains($0) } ?? "there"
        let ask = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let sender = request.senderName.isEmpty ? "Lia" : (request.senderName.split(separator: " ").first.map(String.init) ?? "Lia")
        if let context = request.replyContext, !context.isEmpty {
            return "Hi \(name),\n\nThanks for the note. \(ask.prefix(1).uppercased() + ask.dropFirst()).\n\nBest,\n\(sender)"
        }
        return "Hi \(name),\n\n\(ask.prefix(1).uppercased() + ask.dropFirst()). Let me know if that works for you.\n\nBest,\n\(sender)"
    }
}
