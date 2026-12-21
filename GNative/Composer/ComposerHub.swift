import AppKit
import Foundation
import GNAppCore
import GNCore
import GNDesign
import GNSync
import GNWeb
import Observation
import SwiftUI

extension EnvironmentValues {
    /// The composer coordinator; `nil` in previews that do not need one.
    @Entry var composerHub: ComposerHub?
}

/// Identifies the message of a composer window (`WindowGroup(for:)` needs a `Codable` value).
struct ComposerWindowID: Codable, Hashable {
    var id: UUID
}

/// Opens and closes composers: the panel at the right of the main window, own windows and the AI Home; runs Send with
/// its undo window and toasts. Everything the composer asks of the domain leaves as a typed `ComposerIntent`
/// (`intentSink`); SW-33b connects it to GNSync. Until then the fixtures only record what would be sent.
@MainActor
@Observable
final class ComposerHub {
    static let windowSceneID = "composer"

    let main: MainWindowModel
    private(set) var ai: any AIComposeService
    private(set) var contacts: any ContactSuggesting
    private(set) var panel: ComposerModel?
    private(set) var aiHome: AIHomeModel?
    private(set) var windows: [UUID: ComposerModel] = [:]
    /// What would have gone to the domain (fixtures and tests).
    private(set) var sent: [OutgoingDraft] = []
    var undoSeconds = 5
    /// Real data: set by `attach`. Without it the hub runs on the fixtures.
    @ObservationIgnored var services: AppServices?
    @ObservationIgnored private var flow: ComposerSendFlow?
    @ObservationIgnored private var backend: LiveComposerBackend?
    @ObservationIgnored var preferences: LivePreferences?
    @ObservationIgnored private var events: Task<Void, Never>?
    var liveSenders: [ComposerSender] = []
    var liveSignatures: [AccountID: [ComposerSignature]] = [:]
    var liveTemplates: [ComposerTemplate] = []
    /// The messages in the outbox the hub follows, by send id: it reports their end ("Message sent", failures).
    @ObservationIgnored private var tickets: [Int64: SendTicket] = [:]

    @ObservationIgnored var intentSink: (ComposerIntent) -> Void = { _ in }
    /// "Set up AI…" in the composer; the main window sets it to open Settings › AI.
    @ObservationIgnored var openSettings: () -> Void = { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
    @ObservationIgnored private var sessions: [UUID: ComposerSession] = [:]
    @ObservationIgnored private var pendingSend: Task<Void, Never>?
    @ObservationIgnored private var homeTask: Task<Void, Never>?
    @ObservationIgnored private var pickTask: Task<Void, Never>?

    init(main: MainWindowModel, ai: any AIComposeService = FakeAIComposeService(), contacts: any ContactSuggesting = FixtureContacts()) {
        self.main = main
        self.ai = ai
        self.contacts = contacts
    }

    // MARK: Models and sessions

    var senders: [ComposerSender] {
        let list = services == nil ? FixtureComposer.senders(for: main.accounts) : liveSenders
        // Before the accounts load there is nobody to send from; a placeholder keeps the model valid.
        let placeholder = ComposerSender(accountID: AccountID("none"), accountName: "Account", name: FixtureComposer.userName, email: "me@example.invalid")
        return list.isEmpty ? [placeholder] : list
    }

    func makeModel(
        mode: ComposerMode = .new, source: ReplySource? = nil, preferred: ComposerSender? = nil, to: [EmailAddress] = [], bodyHTML: String? = nil
    ) -> ComposerModel {
        let accounts = main.accounts
        let live = services != nil
        let preferredSender = preferred ?? senders.first { $0.accountID == main.selection.scope.accountID && !$0.isAlias }
        let model = ComposerModel(
            mode: mode, source: source, senders: senders, preferredSender: preferredSender,
            signatures: live ? liveSignatures : FixtureComposer.signatures(for: accounts),
            defaultSignatures: live ? defaultSignatures(for: mode) : FixtureComposer.defaultSignatures(for: accounts),
            templates: live ? liveTemplates : FixtureComposer.templates, initialTo: to, calendar: main.calendar, clock: { [main] in main.now }
        )
        if let bodyHTML { model.bodyHTML = bodyHTML }
        model.onIntent = { [weak self] intent in self?.handle(intent, model: model) }
        return model
    }

    func session(for model: ComposerModel) -> ComposerSession {
        if let existing = sessions[model.id] { return existing }
        let session = ComposerSession(model: model, ai: ai)
        sessions[model.id] = session
        return session
    }

    private func release(_ model: ComposerModel) {
        sessions[model.id]?.stop()
        sessions[model.id] = nil
    }

    func tint(of model: ComposerModel) -> AccountTint { main.tintFor(model.accountID) }

    // MARK: Open and close

    /// New message in the right pane.
    func compose(to: [EmailAddress] = []) {
        aiHome = nil
        if let panel { release(panel) }
        panel = makeModel(to: to)
    }

    func compose(mode: ComposerMode, source: ReplySource, body: String? = nil) {
        aiHome = nil
        if let panel { release(panel) }
        let model = makeModel(mode: mode, source: source)
        if let body, !body.isEmpty { model.bodyHTML = Self.paragraphs(body) + model.bodyHTML }
        panel = model
    }

    /// A model for an own window (⇧⌘N or a pop-out of a reply). The caller opens the window with the returned id.
    func newWindowModel(mode: ComposerMode = .new, source: ReplySource? = nil, body: String? = nil) -> ComposerWindowID {
        let model = makeModel(mode: mode, source: source)
        if let body, !body.isEmpty { model.bodyHTML = Self.paragraphs(body) + model.bodyHTML }
        windows[model.id] = model
        return ComposerWindowID(id: model.id)
    }

    /// Moves the panel message into its own window.
    func popOut(_ model: ComposerModel) -> ComposerWindowID {
        if panel?.id == model.id { panel = nil }
        windows[model.id] = model
        return ComposerWindowID(id: model.id)
    }

    func closePanel(discard: Bool) {
        guard let panel else { return }
        if discard || panel.isBlank { handle(.discard(draftID: panel.id), model: panel) }
        release(panel)
        self.panel = nil
    }

    func closeWindow(_ id: UUID) {
        guard let model = windows[id] else { return }
        release(model)
        windows[id] = nil
    }

    // MARK: AI Home

    func openAIHome() {
        if let panel, !panel.isBlank { return }
        if let panel { release(panel); self.panel = nil }
        let home = AIHomeModel()
        aiHome = home
        Task { home.availability = await ai.availability() }
    }

    func closeAIHome() {
        homeTask?.cancel()
        pickTask?.cancel()
        aiHome = nil
    }

    /// The chip "From Nodo · picked for Tomás" follows what the user types.
    func promptChanged() {
        guard let home = aiHome else { return }
        pickTask?.cancel()
        let prompt = home.prompt
        guard home.senderOverride == nil else { return }
        pickTask = Task { [ai, senders] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            home.pick = prompt.isEmpty ? nil : await ai.pickSender(for: prompt, among: senders.filter { !$0.isAlias })
        }
    }

    func chooseSender(_ sender: ComposerSender) {
        guard let home = aiHome else { return }
        home.senderOverride = sender
        home.pick = AISenderPick(sender: sender, recipientName: home.pick?.recipientName)
    }

    func submitAIHome() {
        guard let home = aiHome, home.canSubmit else { return }
        home.phase = .writing
        home.failed = false
        homeTask = Task { [weak self] in
            guard let self else { return }
            if await ai.availability() == .notConfigured {
                home.availability = .notConfigured
                home.phase = .idle
                return
            }
            let candidates = senders.filter { !$0.isAlias }
            let pick: AISenderPick? = if let chosen = home.senderOverride {
                AISenderPick(sender: chosen, recipientName: home.pick?.recipientName)
            } else {
                await ai.pickSender(for: home.prompt, among: candidates)
            }
            home.pick = pick
            let recipient = await recipient(named: pick?.recipientName)
            let request = AIDraftRequest(
                prompt: home.prompt, recipients: recipient.map { [$0] } ?? [], senderName: pick?.sender.name ?? defaultSenderName
            )
            var text = ""
            do {
                for try await chunk in ai.draft(request) {
                    if Task.isCancelled { break }
                    text += chunk
                }
            } catch {
                home.phase = .idle
                home.failed = true
                return
            }
            guard !Task.isCancelled else { home.phase = .idle; return }
            let model = makeModel(mode: .new, preferred: pick?.sender, to: recipient.map { [$0] } ?? [], bodyHTML: Self.paragraphs(text))
            aiHome = nil
            panel = model
        }
    }

    /// The person a prompt names ("to Tomás"): a fixture person, or the best contact in the store.
    private func recipient(named name: String?) async -> EmailAddress? {
        guard let name else { return nil }
        if services == nil { return FixtureComposer.people.first { $0.displayName.hasPrefix(name) } }
        return await contacts.suggestions(matching: name, limit: 1).first.map { EmailAddress(name: $0.name, email: $0.email) }
    }

    func stopAIHome() {
        homeTask?.cancel()
        aiHome?.phase = .idle
    }

    /// Plain text as editor HTML: one `div` per line.
    static func paragraphs(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.isEmpty ? "<div><br></div>" : "<div>\(ComposerReply.escape(String(line)))</div>"
        }.joined()
    }

    // MARK: Reader hand-offs

    /// "Draft with AI" in the reply box: streams into the reply text of the conversation.
    func draftReply(into conversation: ConversationViewModel) {
        guard let content = conversation.content, let last = content.messages.last else { return }
        let request = AIDraftRequest(
            prompt: "Reply to \(last.sender.firstName)", subject: content.subject,
            recipients: [EmailAddress(name: last.sender.name, email: last.sender.email)], replyContext: last.plainText,
            senderName: content.meName
        )
        conversation.replyText = ""
        conversation.isReplyFocused = true
        Task { [ai] in
            guard await ai.availability() == .ready else { return }
            do {
                for try await chunk in ai.draft(request) { conversation.replyText += chunk }
            } catch {
                conversation.replyText = ""
            }
        }
    }

    func replySource(from conversation: ConversationViewModel, messageID: String?) -> ReplySource? {
        guard let content = conversation.content,
              let message = messageID.flatMap({ id in content.messages.first { $0.id == id } }) ?? content.messages.last else { return nil }
        func address(_ participant: ConversationParticipant) -> EmailAddress {
            EmailAddress(name: participant.name.isEmpty ? nil : participant.name, email: participant.email)
        }
        return ReplySource(
            threadKey: content.key, messageID: message.id, sender: address(message.sender), to: message.to.map(address), cc: message.cc.map(address),
            subject: content.subject, date: message.date, html: nil, plainText: message.plainText
        )
    }

    // MARK: Real data

    /// Connects the hub to the services: senders and aliases, signatures, templates, contacts, the outbox with its undo window and AI.
    func attach(services: AppServices, ai: any AIComposeService, preferences: LivePreferences) {
        self.services = services
        self.ai = ai
        self.preferences = preferences
        contacts = StoreContacts(services: services)
        let backend = LiveComposerBackend(services: services)
        self.backend = backend
        flow = ComposerSendFlow(backend: backend) { [weak preferences] in TimeInterval(preferences?.app.writing.undoSend.seconds ?? 5) }
        events?.cancel()
        events = Task { [weak self] in
            for await item in services.sendUpdates { self?.sendUpdated(item.update, account: item.accountID) }
        }
        Task { await refreshLibrary() }
    }

    // MARK: Intents and sending

    private func handle(_ intent: ComposerIntent, model: ComposerModel) {
        intentSink(intent)
        switch intent {
        case let .saveDraft(draft):
            guard let backend else {
                // Fixtures: saving always works.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    model.draftSaved(at: main.now)
                }
                return
            }
            Task { @MainActor in
                do {
                    try await backend.save(draft)
                    model.draftSaved(at: main.now)
                } catch {
                    model.draftSaveFailed()
                }
            }
        case let .discard(draftID):
            if let backend { Task { await backend.discard(draftID: draftID, account: model.accountID) } }
        default:
            break
        }
    }

    /// Validates, serializes and starts the undo window. `completion` runs when the composer should close.
    func send(_ model: ComposerModel, completion: @escaping @MainActor () -> Void = {}) {
        if let blocker = model.blocker {
            main.toasts.show(ToastRequest(kind: .info, message: Self.message(for: blocker), accountID: model.accountID, duration: 4))
            return
        }
        let session = session(for: model)
        model.isSending = true
        Task { [weak self] in
            guard let self else { return }
            let html = await session.controller.serialize()
            let text = await session.controller.plainText()
            model.isSending = false
            guard let draft = model.makeOutgoing(html: html, plainText: text) else { return }
            release(model)
            if panel?.id == model.id { panel = nil }
            completion()
            await start(draft, model: model)
        }
    }

    /// A reply written in the reader's reply box goes out the same way as a message from the composer.
    func sendQuickReply(_ text: String, from account: AccountID, conversation: ConversationViewModel) async -> Bool {
        guard let source = replySource(from: conversation, messageID: nil) else { return false }
        let sender = senders.first { $0.accountID == account && !$0.isAlias }
        let model = makeModel(mode: conversation.replyAll ? .replyAll : .reply, source: source, preferred: sender)
        guard let draft = model.makeOutgoing(html: Self.paragraphs(text), plainText: text) else { return false }
        return await start(draft, model: model)
    }

    @discardableResult
    private func start(_ draft: OutgoingDraft, model: ComposerModel) async -> Bool {
        let account = draft.from.accountID
        guard let flow else {
            startFixture(draft, model: model)
            return true
        }
        switch await flow.send(draft) {
        case let .queued(ticket, seconds):
            tickets[ticket.id] = ticket
            if seconds > 0 {
                main.toasts.show(.sending(seconds: seconds, account: account)) { [weak self] in self?.undo(ticket, model: model) }
            }
            return true
        case let .scheduled(ticket, date):
            tickets[ticket.id] = ticket
            let when = Self.dayText(date, calendar: main.calendar)
            main.toasts.show(
                ToastRequest(kind: .undoable, message: "Scheduled for \(when)", accountID: account, actionTitle: "Undo", duration: 6)
            ) { [weak self] in self?.undo(ticket, model: model) }
            return true
        case .failed:
            // Nothing was queued: the message comes back so the text is not lost.
            reopen(model, with: draft)
            main.toasts.show(
                ToastRequest(kind: .failure, message: "Couldn’t send the message.", accountID: account, actionTitle: "Retry", duration: 8)
            ) { [weak self] in self?.send(model) }
            return false
        }
    }

    /// The outbox reports how a queued message ended.
    private func sendUpdated(_ update: SendUpdate, account: AccountID) {
        guard let ticket = tickets[update.sendID] else { return }
        switch update.phase {
        case .sent:
            flow?.settle(ticket)
            tickets[update.sendID] = nil
            main.toasts.show(.sent(account: account))
        case .waiting:
            main.toasts.show(ToastRequest(kind: .info, message: "Queued. It sends when you’re back online.", accountID: account, duration: 4))
        case let .failed(_, retryable):
            main.toasts.show(
                ToastRequest(kind: .failure, message: "Couldn’t send the message.", accountID: account, actionTitle: retryable ? "Retry" : nil, duration: 8)
            ) { [weak self] in
                guard let services = self?.services else { return }
                Task { try? await services.sendNow(account: account, id: update.sendID) }
            }
        case .cancelled:
            tickets[update.sendID] = nil
        case .pending, .sending:
            break
        }
    }

    /// Undo send: the queue gives the message back and the composer reopens with it (a scheduled message too).
    private func undo(_ ticket: SendTicket, model: ComposerModel) {
        guard let flow else { return }
        Task { [weak self] in
            guard let self else { return }
            guard let draft = await flow.undo(ticket) else {
                main.toasts.show(ToastRequest(kind: .info, message: "Too late to undo: the message is on its way.", accountID: ticket.accountID, duration: 4))
                return
            }
            tickets[ticket.id] = nil
            reopen(model, with: draft)
        }
    }

    private func reopen(_ model: ComposerModel, with draft: OutgoingDraft) {
        if let panel { release(panel) }
        model.restore(draft)
        panel = model
    }

    // MARK: Fixtures

    /// Without services: the fixtures only record what would be sent, with a timer for the undo window.
    private func startFixture(_ draft: OutgoingDraft, model: ComposerModel) {
        pendingSend?.cancel()
        let account = draft.from.accountID
        if let date = draft.scheduledAt {
            commit(draft)
            let when = Self.dayText(date, calendar: main.calendar)
            main.toasts.show(
                ToastRequest(kind: .undoable, message: "Scheduled for \(when)", accountID: account, actionTitle: "Undo", duration: 6)
            ) { [weak self] in self?.undoFixture(draft, model: model) }
            return
        }
        if main.isOffline {
            commit(draft)
            main.toasts.show(ToastRequest(kind: .info, message: "Queued. It sends when you’re back online.", accountID: account, duration: 4))
            return
        }
        let seconds = undoSeconds
        main.toasts.show(.sending(seconds: seconds, account: account)) { [weak self] in self?.undoFixture(draft, model: model) }
        pendingSend = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            commit(draft)
            main.toasts.show(.sent(account: account))
        }
    }

    private func commit(_ draft: OutgoingDraft) {
        sent.append(draft)
        intentSink(.send(draft))
    }

    private func undoFixture(_ draft: OutgoingDraft, model: ComposerModel) {
        pendingSend?.cancel()
        if let index = sent.lastIndex(of: draft) { sent.remove(at: index) }
        reopen(model, with: draft)
    }

    static func message(for blocker: SendBlocker) -> String {
        switch blocker {
        case .noRecipients: "Add a recipient before sending."
        case let .invalidAddress(address): "“\(address)” is not a valid address."
        case .alreadySending: "Already sending."
        }
    }

    static func dayText(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d 'at' HH:mm"
        return formatter.string(from: date)
    }
}

extension AccountScope {
    var accountID: AccountID? {
        if case let .account(id) = self { id } else { nil }
    }
}
