import Foundation
import GNCore
import GNDesign
import GNWeb
import Observation

/// Where the reader gets a conversation from. SW-33 implements it over GNStore; the fixtures implement it today.
protocol ConversationProviding: Sendable {
    func conversation(for key: ThreadKey) async throws -> ConversationContent
}

/// Presentation state of the conversation reader. It knows nothing about the store: it loads a
/// `ConversationContent` and reports what the user does as typed `ConversationIntent`s.
@MainActor
@Observable
final class ConversationViewModel {
    enum Phase: Equatable {
        case none
        case loading(ThreadKey)
        case failed(ThreadKey)
        case loaded(ConversationContent)
    }

    /// What happened to the reply the user is writing.
    enum ReplyProgress: Equatable {
        case editing
        case sending
        case failed
    }

    private(set) var phase: Phase = .none
    private(set) var currentKey: ThreadKey?
    /// Messages open as cards.
    var open: Set<String> = []
    /// "Show N earlier messages" was used.
    var showEarlier = false
    /// Messages whose recipients line is expanded ("to me ⌄").
    var detailsOpen: Set<String> = []
    /// Messages for which the user chose "Load images".
    private(set) var imagesLoaded: Set<String> = []
    var isOffline = false
    /// Messages whose quoted text is expanded ("•••").
    var quoteOpen: Set<String> = []
    /// Quick replies written by the AI (Settings › AI); `nil` until they arrive, then they replace the content's own.
    private(set) var aiSuggestions: [String]?
    /// Produces the suggestions (or "More ideas": `previous` are the ones already shown). The host sets it when AI is set up.
    var suggestionLoader: (@MainActor (ConversationContent, [String]) async -> [String])?
    /// "Summarize" in ⋯.
    enum SummaryState: Equatable {
        case none
        case loading
        case text(String)
        case failed
        case needsSetup
    }

    private(set) var summary: SummaryState = .none
    var replyText = "" {
        didSet {
            guard replyText != oldValue else { return }
            if let currentKey { drafts[currentKey] = replyText }
            if progress == .failed { progress = .editing }
        }
    }
    private(set) var progress: ReplyProgress = .editing
    var isReplyFocused = false
    var replyAll = false
    var fromAccount: AccountID?
    // Find (⌘F) and zoom (⌘+, ⌘−, ⌘0) of the message bodies.
    var isFinding = false
    var findText = ""
    private(set) var findMiss = false
    private var userZoom: CGFloat = 1
    /// Settings › Appearance › Text Size, multiplied by the user's own zoom (⌘+ / ⌘−).
    var baseZoom: CGFloat = 1
    var zoom: CGFloat { userZoom * baseZoom }
    /// Settings › Reading & Privacy › "Message appearance in Dark Mode" (the host sets it).
    var darkMode: MessageDarkMode = .automatic
    /// "View in Light" / "View in Dark" per message, for as long as the conversation is open (not persisted).
    private(set) var lookOverrides: [String: MessageDarkMode] = [:]
    /// Messages that are on a light paper card in the dark theme right now (the body view reports it).
    private(set) var paperMessages: Set<String> = []

    func darkMode(for messageID: String) -> MessageDarkMode { lookOverrides[messageID] ?? darkMode }
    func isOnPaper(_ messageID: String) -> Bool { paperMessages.contains(messageID) }
    func setPaper(_ paper: Bool, for messageID: String) {
        if paper { paperMessages.insert(messageID) } else { paperMessages.remove(messageID) }
    }

    /// ⋯ › View in Light / View in Dark: flips what the message shows now.
    func toggleLook(for messageID: String) {
        lookOverrides[messageID] = isOnPaper(messageID) ? .automatic : .alwaysLight
    }

    /// View › Show with Light Background: flips every open message.
    func toggleLightBackground() {
        for id in content?.messages.map(\.id) ?? [] where open.contains(id) { toggleLook(for: id) }
    }
    /// The last intent sent to the app (also what previews and captures read).
    private(set) var lastIntent: ConversationIntent?

    let calendar: Calendar
    private let clock: @MainActor () -> Date
    private let provider: any ConversationProviding
    /// The host (main window, message window, SW-33) handles intents here.
    var onIntent: (ConversationIntent) -> Void = { _ in }
    private var drafts: [ThreadKey: String] = [:]
    private var loadTask: Task<Void, Never>?
    /// One web view per open message, created on demand and dropped when the message collapses or the thread changes.
    private var bodies: [String: MessageWebController] = [:]
    private var findCursor = 0

    var now: Date { clock() }

    init(provider: any ConversationProviding, calendar: Calendar = .current, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.calendar = calendar
        self.clock = clock
    }

    var content: ConversationContent? {
        if case let .loaded(content) = phase { return content }
        return nil
    }

    // MARK: Loading

    /// Shows a conversation (or nothing). Loading runs in the background.
    func show(_ key: ThreadKey?) {
        loadTask?.cancel()
        guard let key else {
            currentKey = nil
            phase = .none
            return
        }
        guard key != currentKey || phase == .none else { return }
        loadTask = Task { await load(key) }
    }

    /// Loads and waits (captures and "Try Again" use it).
    func load(_ key: ThreadKey) async {
        currentKey = key
        resetViewState()
        replyText = drafts[key] ?? ""
        phase = .loading(key)
        do {
            let content = try await provider.conversation(for: key)
            guard !Task.isCancelled, currentKey == key else { return }
            open = ConversationLayout.initiallyOpen(content.messages)
            fromAccount = key.accountID
            aiSuggestions = nil
            summary = .none
            phase = .loaded(content)
            refreshSuggestions()
        } catch {
            guard !Task.isCancelled, currentKey == key else { return }
            phase = .failed(key)
        }
    }

    func retryLoad() {
        guard let key = currentKey else { return }
        perform(.retryLoad(key))
        loadTask?.cancel()
        loadTask = Task { await load(key) }
    }

    private func resetViewState() {
        bodies = [:]
        open = []
        showEarlier = false
        detailsOpen = []
        imagesLoaded = []
        progress = .editing
        isReplyFocused = false
        replyAll = false
        isFinding = false
        findText = ""
        findMiss = false
        findCursor = 0
    }

    // MARK: Layout

    var entries: [ConversationEntry] {
        guard let content else { return [] }
        return ConversationLayout.entries(messages: content.messages, open: open, showEarlier: showEarlier, calendar: calendar)
    }

    var isNewDraft: Bool { content.map { ConversationLayout.isNewDraft($0.messages) } ?? false }

    var replyState: ReplyState {
        switch progress {
        case .sending: .sending
        case .failed: .failed
        case .editing:
            if isOffline && !replyText.isEmpty { .queuedOffline } else if !replyText.isEmpty || isReplyFocused { .inProgress } else { .idle }
        }
    }

    func message(_ id: String) -> ConversationMessage? { content?.messages.first { $0.id == id } }

    /// A reply draft of mine was clicked: its text goes into the reply box, which takes the focus.
    func openDraft(_ id: String) {
        guard let message = message(id), message.isDraft else { return }
        if replyText.isEmpty { replyText = message.snippet.trimmingCharacters(in: .whitespacesAndNewlines) }
        isReplyFocused = true
    }

    func toggleOpen(_ id: String) {
        if open.contains(id) { open.remove(id) } else { open.insert(id) }
    }

    func toggleDetails(_ id: String) {
        if detailsOpen.contains(id) { detailsOpen.remove(id) } else { detailsOpen.insert(id) }
    }

    /// Unfolds the earlier messages in place; the user then opens whichever one they want.
    func expandEarlier() { showEarlier = true }

    // MARK: Remote content

    /// Senders whose images load without asking ("Always load from this sender"): the choice is kept between launches.
    static let trustedSendersKey = "gn.pref.remote-image-senders"
    private(set) var trustedSenders: Set<String> = Set(UserDefaults.standard.stringArray(forKey: ConversationViewModel.trustedSendersKey) ?? [])

    func loadImages(for id: String) {
        imagesLoaded.insert(id)
        if let sender = message(id)?.sender.email.lowercased(), !sender.isEmpty, !(message(id)?.sender.isMe ?? true) {
            trustedSenders.insert(sender)
            UserDefaults.standard.set(trustedSenders.sorted(), forKey: Self.trustedSendersKey)
        }
    }

    /// Settings › Reading, read when a message is shown so a change applies to the next one. Hosts and tests may replace it.
    var readingPreferences: @MainActor () -> ReadingPreferences = { PreferencesStorage().loadReading() }

    /// Remote images load unless the thread is in Spam or the user prevents them everywhere; "Load images" and trusted
    /// senders override either block.
    func remoteContent(for id: String) -> RemoteContent {
        if imagesLoaded.contains(id) { return .imagesAllowed }
        if let sender = message(id)?.sender.email.lowercased(), trustedSenders.contains(sender) { return .imagesAllowed }
        guard let content else { return .blocked }
        return RemoteContentPolicy.mode(
            labelIDs: content.labelIDs, mailbox: content.mailbox, preventRemoteImages: readingPreferences().preventRemoteImages
        )
    }

    // MARK: Quotes, AI

    func toggleQuote(_ id: String) {
        if quoteOpen.contains(id) { quoteOpen.remove(id) } else { quoteOpen.insert(id) }
    }

    var suggestions: [String] { aiSuggestions ?? content?.suggestions ?? [] }

    func refreshSuggestions(more: Bool = false) {
        guard let content, let suggestionLoader else { return }
        let previous = more ? suggestions : []
        let key = content.key
        Task { [weak self] in
            let list = await suggestionLoader(content, previous)
            guard let self, currentKey == key, !list.isEmpty else { return }
            aiSuggestions = list
        }
    }

    func setSummary(_ state: SummaryState) { summary = state }

    // MARK: Intents

    func perform(_ intent: ConversationIntent) {
        lastIntent = intent
        onIntent(intent)
    }

    func reply(to messageID: String, all: Bool) {
        guard let key = currentKey else { return }
        replyAll = all
        isReplyFocused = true
        perform(all ? .replyAll(key, messageID: messageID) : .reply(key, messageID: messageID))
    }

    func downloadAttachments(of messageID: String) {
        guard let key = currentKey else { return }
        perform(.downloadAttachments(key, messageID: messageID))
    }

    func forward(_ messageID: String) {
        guard let key = currentKey else { return }
        perform(.forward(key, messageID: messageID))
    }

    func toggleStar(_ messageID: String) {
        guard let key = currentKey, case var .loaded(content) = phase,
              let index = content.messages.firstIndex(where: { $0.id == messageID }) else { return }
        content.messages[index].isStarred.toggle()
        phase = .loaded(content)
        perform(.setStarred(key, messageID: messageID, starred: content.messages[index].isStarred))
    }

    func unsnooze() {
        guard let key = currentKey, case var .loaded(content) = phase else { return }
        content.snoozedUntil = nil
        phase = .loaded(content)
        perform(.unsnooze(key))
    }

    // MARK: Reply box

    func applySuggestion(_ text: String) {
        replyText = text
        isReplyFocused = true
    }

    func sendReply() {
        guard let key = currentKey, let from = fromAccount ?? currentKey?.accountID,
              !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, progress != .sending else { return }
        progress = .sending
        perform(.sendReply(key, text: replyText, fromAccount: from))
    }

    /// The host reports how sending ended: success clears the box, failure keeps the text and shows the error.
    func replyDidFinish(success: Bool) {
        if success {
            replyText = ""
            progress = .editing
            isReplyFocused = false
        } else {
            progress = .failed
        }
    }

    func popOutReply() {
        guard let key = currentKey else { return }
        perform(.popOutReply(key, text: replyText))
    }

    // MARK: Zoom and find

    func zoomIn() { userZoom = min(userZoom + 0.1, 2) }
    func zoomOut() { userZoom = max(userZoom - 0.1, 0.6) }
    func resetZoom() { userZoom = 1 }

    func bodyController(for id: String) -> MessageWebController {
        if let existing = bodies[id] { return existing }
        let controller = MessageWebController()
        bodies[id] = controller
        return controller
    }

    func releaseBody(for id: String) { bodies[id] = nil }

    func toggleFind() {
        isFinding.toggle()
        if !isFinding { findText = ""; findMiss = false }
    }

    /// Finds the next match in the open messages, in order, starting at the one that matched last.
    func findNext(backwards: Bool = false) async {
        guard let content, !findText.isEmpty else { return }
        let ids = content.messages.map(\.id).filter { bodies[$0] != nil }
        guard !ids.isEmpty else { return }
        let count = ids.count
        let start = min(findCursor, count - 1)
        for step in 0..<count {
            let offset = backwards ? count - step : step
            let position = (start + offset) % count
            guard let controller = bodies[ids[position]] else { continue }
            if await controller.find(findText, backwards: backwards, wraps: false) {
                findCursor = position
                findMiss = false
                return
            }
        }
        // Nothing after the cursor: start over from the first message.
        if findCursor != 0, let controller = bodies[ids[0]], await controller.find(findText, backwards: false, wraps: true) {
            findCursor = 0
            findMiss = false
            return
        }
        findMiss = true
    }
}
