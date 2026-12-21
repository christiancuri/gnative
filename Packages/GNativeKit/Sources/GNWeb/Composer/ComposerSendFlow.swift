import Foundation
import GNCore

/// A message in the send queue.
public struct SendTicket: Hashable, Sendable {
    public var id: Int64
    public var accountID: AccountID
    public var scheduledAt: Date?

    public init(id: Int64, accountID: AccountID, scheduledAt: Date? = nil) {
        self.id = id
        self.accountID = accountID
        self.scheduledAt = scheduledAt
    }
}

/// What the composer needs from the domain (the app implements it over `AppServices`; tests use a fake).
public protocol ComposerBackend: Sendable {
    /// Queues the message: it leaves after `undoDelay` seconds, or at `draft.scheduledAt`. Offline it waits in the queue.
    func send(_ draft: OutgoingDraft, undoDelay: TimeInterval) async throws -> SendTicket
    /// Takes the message back. `false` when the undo window is over.
    func cancel(_ ticket: SendTicket) async throws -> Bool
    func save(_ draft: OutgoingDraft) async throws
    func discard(draftID: UUID, account: AccountID) async
}

/// Send and undo send, without any view: the queue is the domain's, this keeps what is needed to reopen the draft.
@MainActor
public final class ComposerSendFlow {
    public enum Result: Equatable {
        /// In the undo window of `seconds`.
        case queued(SendTicket, seconds: Int)
        case scheduled(SendTicket, Date)
        case failed(String)
    }

    private let backend: any ComposerBackend
    private let undoDelay: @MainActor () -> TimeInterval
    private var drafts: [SendTicket: OutgoingDraft] = [:]

    public init(backend: any ComposerBackend, undoDelay: @escaping @MainActor () -> TimeInterval) {
        self.backend = backend
        self.undoDelay = undoDelay
    }

    public func send(_ draft: OutgoingDraft) async -> Result {
        let delay = draft.scheduledAt == nil ? undoDelay() : 0
        do {
            let ticket = try await backend.send(draft, undoDelay: delay)
            drafts[ticket] = draft
            if let date = draft.scheduledAt { return .scheduled(ticket, date) }
            return .queued(ticket, seconds: Int(delay.rounded()))
        } catch {
            return .failed("Couldn’t send the message.")
        }
    }

    /// Undo send. Returns the message to reopen in the composer, or `nil` when it was too late (it is already on its way).
    public func undo(_ ticket: SendTicket) async -> OutgoingDraft? {
        guard let draft = drafts[ticket] else { return nil }
        guard (try? await backend.cancel(ticket)) == true else { return nil }
        drafts[ticket] = nil
        return draft
    }

    /// The window is over; the ticket is no longer needed.
    public func settle(_ ticket: SendTicket) { drafts[ticket] = nil }
}
