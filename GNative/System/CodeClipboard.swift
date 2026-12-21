import AppKit

/// Puts a sign-in code on the clipboard and, when the preference is on, clears it 90 seconds later (only if nothing else was copied).
@MainActor
enum CodeClipboard {
    private static var pending: Task<Void, Never>?

    static func copy(_ code: String, clearAfter: Bool) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(code, forType: .string)
        pending?.cancel()
        guard clearAfter else { return }
        let count = board.changeCount
        pending = Task {
            try? await Task.sleep(for: .seconds(90))
            guard !Task.isCancelled, board.changeCount == count else { return }
            board.clearContents()
        }
    }
}
