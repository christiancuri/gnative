import Foundation
import GNCore
import GNWeb
import Observation

/// State of the AI Home: the prompt and which of its three states shows.
@MainActor
@Observable
final class AIHomeModel {
    enum Phase: Hashable {
        case idle
        case writing
    }

    var prompt = ""
    var phase: Phase = .idle
    var availability: AIAvailability = .ready
    /// The account the AI chose for the prompt, and who it is for.
    var pick: AISenderPick?
    /// The user swapped the chosen account by hand: the AI stops choosing.
    var senderOverride: ComposerSender?
    var failed = false

    var isNotConfigured: Bool { availability == .notConfigured }
    var canSubmit: Bool { !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && phase == .idle && !isNotConfigured }
}
