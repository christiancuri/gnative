import AppKit
import GNAppCore
import GNCore
import GNDesign
import GNWeb
import Observation
import SwiftUI

/// Everything that ties the app to the system and is not a window of its own: the Dock icon, `mailto:` links, the Focus filter, the menu
/// bar item, the code HUD, Gmail's single keys, the app menus and the onboarding. One instance per app run (`SystemScenes` makes it).
@MainActor
@Observable
final class SystemIntegration {
    static var shared: SystemIntegration?
    private static let onboardingKey = "gn.onboarding.completed"

    let main: MainWindowModel
    let composer: ComposerHub
    let center = MenuCommandCenter()
    private(set) var recentCodes = RecentCodes()
    private(set) var focus = FocusFilterState()
    @ObservationIgnored let preferences = LivePreferences()
    @ObservationIgnored private let hud = CodeHUDController()
    @ObservationIgnored private let folders = GoToFolderController()
    @ObservationIgnored private let onboarding = OnboardingController()
    @ObservationIgnored private lazy var keys = SingleKeyMonitor(
        center: center, set: { [main] in main.shortcutSet }, composerOpen: { [composer] in composer.panel != nil || composer.aiHome != nil }
    )
    @ObservationIgnored private var attachedServices: AppServices?
    @ObservationIgnored private var codeTask: Task<Void, Never>?
    @ObservationIgnored private var sendTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var onboardingHandled = false
    @ObservationIgnored private var clipboardClear: Task<Void, Never>?

    init(main: MainWindowModel, composer: ComposerHub) {
        self.main = main
        self.composer = composer
    }

    /// The menu bar item shows with "Hide Dock icon" (it is the way back in), "Show menu bar item" or "Show unread count in menu bar".
    var menuBarVisible: Bool {
        let general = preferences.app.general
        return general.hideDockIcon || general.showMenuBarItem || general.showUnreadCountInMenuBar
    }

    #if DEBUG
    /// The capture fills the menu bar menu with fictional codes.
    func preload(codes: [LoginCodeArrival]) { for code in codes { recentCodes.record(code) } }
    #endif

    // MARK: Start

    func start() {
        guard !started else { return }
        started = true
        preferences.onChange = { [weak self] _ in self?.applyPreferences() }
        applyPreferences()
        registerCommands()
        keys.start()
        MailtoHandler.shared.install { [weak self] draft in self?.open(draft) }
        FocusFilterBridge.install { [weak self] visible in
            self?.focus = FocusFilterState(visibleAccounts: visible)
            self?.main.setFocusVisible(visible)
        }
        watch()
    }

    /// The Dock icon follows "Hide Dock icon".
    func applyPreferences() {
        let hide = preferences.app.general.hideDockIcon
        let policy: NSApplication.ActivationPolicy = hide ? .accessory : .regular
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    /// Follows what the app learns later: the services (codes), the accounts (Focus list, onboarding).
    private func watch() {
        withObservationTracking {
            _ = main.services
            _ = main.accounts
            _ = main.isLoading
            _ = main.startupProblem
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.watch()
            }
        }
        refresh()
    }

    private func refresh() {
        FocusAccountDirectory.update(main.accounts)
        if let services = main.services, attachedServices !== services {
            attachedServices = services
            codeTask?.cancel()
            codeTask = Task { [weak self] in
                for await arrival in services.loginCodes { self?.received(arrival) }
            }
            // A Focus filter that was on before the services started applies to them too.
            services.setFocusVisibleAccounts(focus.visibleAccounts)
            main.setFocusVisible(focus.visibleAccounts)
            sendTask?.cancel()
            sendTask = Task { [weak self] in
                for await item in services.sendUpdates {
                    if case let .sent(_, _, late) = item.update.phase, late { self?.showSentLate(item.accountID) }
                }
            }
        }
        showOnboardingIfNeeded()
    }

    // MARK: Onboarding

    private func showOnboardingIfNeeded() {
        guard main.isLive, !AppEnvironment.usesFixtures, !onboardingHandled, !main.isLoading, main.startupProblem == nil, main.services != nil else { return }
        let done = UserDefaults.standard.bool(forKey: Self.onboardingKey)
        guard OnboardingFlow.shouldShow(completedBefore: done, accountCount: main.accounts.count) else { return }
        onboardingHandled = true
        onboarding.show(effects: LiveOnboardingEffects(main: main)) { _ in
            UserDefaults.standard.set(true, forKey: Self.onboardingKey)
        }
    }

    // MARK: Codes

    private func received(_ arrival: LoginCodeArrival) {
        guard focus.isVisible(arrival.accountID) else { return }
        recentCodes.record(arrival)
        let general = preferences.app.general
        if general.copyLoginCodeAutomatically, case let .code(code) = arrival.kind { copy(code) }
        guard general.showLoginCodeHUD, !NSApp.isActive else { return }
        hud.show(content(for: arrival), position: general.codeHUDPosition, offset: general.codeHUDOffset) { [weak self] in self?.activate(arrival) }
    }

    func content(for arrival: LoginCodeArrival) -> HUDContent {
        let account = main.account(arrival.accountID)
        let source = account.map { "\(arrival.sender), to \($0.name)" } ?? arrival.sender
        let tint = main.tintFor(arrival.accountID)
        let logo = arrival.senderAddress.flatMap { LiveConversationProvider.sharedAvatars?.avatar(for: $0)?.fileURL }
        switch arrival.kind {
        case .code: return HUDContent(kind: .code(arrival.displayCode ?? ""), source: source, tint: tint, symbol: "number", logoURL: logo)
        case let .link(url): return HUDContent(kind: .link(url), source: source, tint: tint, symbol: "doc.text", logoURL: logo)
        }
    }

    /// "Sent late": a scheduled or queued message left later than planned (the Mac was off or asleep).
    private func showSentLate(_ account: AccountID) {
        let name = main.account(account)?.name ?? ""
        let content = HUDContent(
            kind: .notice(title: "Sent late", text: "A scheduled message went out later than planned because your Mac was off or asleep."),
            source: name.isEmpty ? "gnative" : "gnative, to \(name)", tint: main.tintFor(account), symbol: "paperplane"
        )
        let general = preferences.app.general
        hud.show(content, position: general.codeHUDPosition, offset: general.codeHUDOffset)
    }

    /// Copies a code or opens a link (the HUD button, a row of the menu bar menu).
    func activate(_ arrival: LoginCodeArrival) {
        switch arrival.kind {
        case let .code(code):
            copy(code)
            // Tapping Copy is an explicit read of that message's thread, whatever the "Mark as read" delay says.
            main.perform(.markRead, on: [ThreadKey(accountID: arrival.accountID, threadID: arrival.threadID)])
        case let .link(url): NSWorkspace.shared.open(url)
        }
    }

    private func copy(_ code: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(code, forType: .string)
        clipboardClear?.cancel()
        guard preferences.app.general.clearClipboardAfterCode else { return }
        let count = board.changeCount
        clipboardClear = Task {
            try? await Task.sleep(for: .seconds(90))
            // Only if nothing else was copied meanwhile.
            guard !Task.isCancelled, board.changeCount == count else { return }
            board.clearContents()
        }
    }

    // MARK: mailto

    /// `mailto:` opens the panel filled in; `cc`, `bcc` and the subject and body come with it.
    func open(_ draft: MailtoDraft) {
        composer.compose(to: draft.to.map { EmailAddress(email: $0) })
        guard let panel = composer.panel else { return }
        panel.cc = draft.cc.map { EmailAddress(email: $0) }
        panel.bcc = draft.bcc.map { EmailAddress(email: $0) }
        panel.showsCc = !panel.cc.isEmpty
        panel.showsBcc = !panel.bcc.isEmpty
        if !draft.subject.isEmpty { panel.subject = draft.subject }
        if !draft.body.isEmpty { panel.bodyHTML = Self.html(fromPlain: draft.body) + panel.bodyHTML }
        showMainWindow()
    }

    static func html(fromPlain text: String) -> String {
        text.components(separatedBy: "\n\n").map { paragraph in
            let escaped = paragraph.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
            return "<p>\(escaped)</p>"
        }.joined()
    }

    func showMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isMiniaturized && $0.isVisible }) ?? NSApp.windows.first(where: \.canBecomeMain) {
            window.makeKeyAndOrderFront(nil)
        } else {
            // No window left (closed with the Dock icon hidden): the system's "reopen" brings one back.
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }

    // MARK: Commands

    private func selectedKeys() -> [ThreadKey] {
        main.selection.rows.map(\.key).filter { main.selection.selected.contains($0) }
    }

    private func perform(_ action: ThreadAction) {
        let keys = selectedKeys()
        guard !keys.isEmpty else { return }
        main.perform(action, on: keys)
    }

    private func step(_ delta: Int) {
        let rows = main.selection.rows
        guard !rows.isEmpty else { return }
        let current = main.selection.focused.flatMap { key in rows.firstIndex { $0.key == key } }
        let next = min(max((current ?? (delta > 0 ? -1 : rows.count)) + delta, 0), rows.count - 1)
        main.selection.selectOnly(rows[next].key)
    }

    private func registerCommands() {
        let goes: [(ShortcutCommand, SystemMailbox)] = [
            (.goInbox, .inbox), (.goStarred, .starred), (.goDrafts, .drafts), (.goSent, .sent), (.goAllMail, .allMail), (.goSpam, .spam), (.goTrash, .trash),
        ]
        for (command, mailbox) in goes { center.register(.shortcut(command)) { [main] in main.select(mailbox: .system(mailbox)) } }
        center.register(.shortcut(.newMessage)) { [weak self] in
            self?.composer.compose()
            self?.showMainWindow()
        }
        center.register(.shortcut(.archive), enabled: hasSelection) { [weak self] in self?.perform(.archive) }
        center.register(.shortcut(.trash), enabled: hasSelection) { [weak self] in self?.perform(.trash) }
        center.register(.reportSpam, enabled: hasSelection) { [weak self] in self?.perform(.reportSpam) }
        center.register(.shortcut(.markUnread), enabled: hasSelection) { [weak self] in
            guard let self, let first = main.selection.rows.first(where: { main.selection.selected.contains($0.key) }) else { return }
            perform(first.isUnread ? .markRead : .markUnread)
        }
        center.register(.shortcut(.star), enabled: hasSelection) { [weak self] in
            guard let self, let first = main.selection.rows.first(where: { main.selection.selected.contains($0.key) }) else { return }
            perform(first.isStarred ? .unstar : .star)
        }
        center.register(.markAllRead, enabled: hasRows) { [main] in main.markAllRead() }
        center.register(.shortcut(.nextConversation), enabled: hasRows) { [weak self] in self?.step(1) }
        center.register(.shortcut(.previousConversation), enabled: hasRows) { [weak self] in self?.step(-1) }
        center.register(.shortcut(.goToFolder)) { [weak self] in
            guard let self else { return }
            folders.show(main: main)
        }
        center.register(.shortcut(.showAllAccounts)) { [main] in main.selectAccount(atRailIndex: 0) }
        for number in 1...9 { center.register(.shortcut(.switchAccount(number))) { [main] in main.selectAccount(atRailIndex: number) } }
        registerSelectionCommands()
        registerReaderCommands()
        registerWindowCommands()
        registerComposerCommands()
        registerParityCommands()
        center.register(.addAccount) { [main] in main.addAccount() }
        center.register(.synchronize) { [main] in Task { await main.refresh() } }
        for filter in ListFilter.allCases { center.register(.filter(filter)) { [main] in main.filter = filter } }
        for (link, address) in Self.helpLinks { center.register(.help(link)) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } } }
    }

    // MARK: More commands

    private var hasSelection: @MainActor () -> Bool { { [main] in !main.selection.selected.isEmpty } }
    private var hasRows: @MainActor () -> Bool { { [main] in !main.selection.rows.isEmpty } }
    private var hasConversation: @MainActor () -> Bool { { [main] in main.activeConversation?.content != nil } }

    /// A conversation's Gmail address (opens in the browser, or goes to the clipboard).
    private func gmailURL(_ key: ThreadKey) -> URL? {
        guard let email = main.account(key.accountID)?.email else { return nil }
        var parts = URLComponents(string: "https://mail.google.com/mail/")
        parts?.path = "/mail/u/\(email)/"
        parts?.fragment = "all/\(key.threadID)"
        return parts?.url
    }

    private func registerSelectionCommands() {
        center.register(.markImportant, enabled: hasSelection) { [main] in main.markImportant() }
        center.register(.shortcut(.moveTo), enabled: hasSelection) { [main] in main.pendingPanel = .move }
        center.register(.shortcut(.editLabels), enabled: hasSelection) { [main] in main.pendingPanel = .labels }
        center.register(.openInGmail, enabled: hasSelection) { [weak self] in
            if let key = self?.main.selection.focused, let url = self?.gmailURL(key) { NSWorkspace.shared.open(url) }
        }
        for command in [AppCommand.copyLink, .copyGmailLink] {
            center.register(command, enabled: hasSelection) { [weak self] in
                guard let key = self?.main.selection.focused, let url = self?.gmailURL(key) else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        }
    }

    private func registerReaderCommands() {
        func lastID(_ main: MainWindowModel) -> String? { main.activeConversation?.content?.messages.last?.id }
        center.register(.shortcut(.reply), enabled: hasConversation) { [main] in
            if let id = lastID(main) { main.activeConversation?.reply(to: id, all: false) }
        }
        center.register(.shortcut(.replyAll), enabled: hasConversation) { [main] in
            if let id = lastID(main) { main.activeConversation?.reply(to: id, all: true) }
        }
        center.register(.shortcut(.forward), enabled: hasConversation) { [main] in
            if let id = lastID(main) { main.activeConversation?.forward(id) }
        }
        center.register(.expandMessages, enabled: hasConversation) { [main] in
            guard let conversation = main.activeConversation, let content = conversation.content else { return }
            conversation.showEarlier = true
            conversation.open = Set(content.messages.map(\.id))
        }
        center.register(.lightBackground, enabled: hasConversation) { [main] in main.activeConversation?.toggleLightBackground() }
    }

    private func registerWindowCommands() {
        center.register(.shortcut(.messageSearch)) { [main] in main.focusSearch() }
        center.register(.toggleSidebar) { [main] in main.sidebarHidden.toggle() }
        center.register(.toggleViewingPane) { [main] in main.readerHidden.toggle() }
    }

    private func registerComposerCommands() {
        let open: @MainActor () -> Bool = { [composer] in composer.panel != nil }
        center.register(.ccField, enabled: open) { [composer] in composer.panel?.showsCc.toggle() }
        center.register(.bccField, enabled: open) { [composer] in composer.panel?.showsBcc.toggle() }
        center.register(.attachFiles, enabled: open) { [composer] in
            if let panel = composer.panel { composer.session(for: panel).chooseFiles() }
        }
        center.register(.sendAgain, enabled: open) { [composer] in
            if let panel = composer.panel { composer.send(panel) }
        }
        center.register(.sendAndArchive, enabled: open) { [composer, main] in
            guard let panel = composer.panel else { return }
            let source = panel.source?.threadKey
            composer.send(panel) { if let source { main.perform(.archive, on: [source]) } }
        }
    }

// MARK: Parity commands

    private var activeSession: ComposerSession? { composer.activeComposer.map { composer.session(for: $0) } }
    private var composerActive: @MainActor () -> Bool { { [composer] in composer.activeComposer != nil } }

    private func registerParityCommands() {
        let live: @MainActor () -> Bool = { [main] in main.services != nil && main.activeConversation?.content != nil }
        let hasAccounts: @MainActor () -> Bool = { [main] in main.services != nil && !main.accounts.isEmpty }
        center.register(.newLabel, enabled: hasAccounts) { [main] in main.newLabel() }
        center.register(.rawSource, enabled: live) { [main] in
            guard let content = main.activeConversation?.content, let last = content.messages.last else { return }
            main.openRawSource(RawSourceID(key: content.key, messageID: last.id, subject: content.subject))
        }
        center.register(.exportPDF, enabled: hasConversation) { [main] in
            guard let content = main.activeConversation?.content else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = ConversationPrinter.fileName(for: content)
            if panel.runModal() == .OK, let url = panel.url { ConversationPrinter.exportPDF(content, to: url) }
        }
        center.register(.printConversation, enabled: hasConversation) { [main] in
            if let content = main.activeConversation?.content { ConversationPrinter.print(content) }
        }
        center.register(.forwardAsAttachment, enabled: live) { [weak self] in
            guard let self, let conversation = main.activeConversation,
                  let source = composer.replySource(from: conversation, messageID: nil) else { return }
            composer.forwardAsAttachment(source)
            showMainWindow()
        }
        let canInclude: @MainActor () -> Bool = { [composer, main] in main.services != nil && composer.activeComposer?.source != nil }
        center.register(.includeOriginalAttachments, enabled: canInclude) { [composer] in
            if let model = composer.activeComposer { composer.attachOriginals(to: model) }
        }
        let canFilter: @MainActor () -> Bool = { [main] in main.services != nil && main.focusedKey != nil }
        center.register(.filterLikeThese, enabled: canFilter) { [weak self] in self?.filterLikeThese() }
        center.register(.insertTemplate, enabled: composerActive) { [weak self] in self?.activeSession?.requestTemplates() }
        center.register(.showFormatBar, enabled: composerActive) { [weak self] in self?.activeSession?.showsFormatBar.toggle() }
        let formats: [(FormatAction, EditorCommand)] = [
            (.bold, .bold), (.italic, .italic), (.underline, .underline), (.bulletedList, .ul), (.numberedList, .ol),
            (.bigger, .bigger), (.smaller, .smaller), (.dashedList, .dashedList), (.indent, .indent), (.outdent, .outdent),
            (.quoteIncrease, .quoteIncrease), (.quoteDecrease, .quoteDecrease), (.codeInline, .code), (.codeBlock, .codeBlock),
        ]
        for (action, command) in formats {
            center.register(.format(action), enabled: composerActive) { [weak self] in self?.activeSession?.controller.exec(command) }
        }
        center.register(.addLink, enabled: composerActive) { [weak self] in self?.activeSession?.addLink() }
        center.register(.clearFormatting, enabled: composerActive) { [weak self] in self?.activeSession?.controller.exec(.removeFormat) }
    }

    /// Settings › account › Filters with the editor filled from the sender and the subject.
    private func filterLikeThese() {
        guard let key = main.focusedKey else { return }
        let content = main.activeConversation?.content
        let message = content?.messages.last { !$0.sender.isMe } ?? content?.messages.last
        let draft = FilterDraft.matching(senderEmail: message?.sender.email, subject: content?.subject ?? main.selection.rows.first { $0.key == key }?.subject)
        FilterPrefill.shared.set(draft, for: key.accountID)
        SettingsRouter.model?.scope = .account(key.accountID)
        SettingsRouter.model?.accountPage = .filters
        main.openSettingsWindow()
    }

    private static let helpLinks: [(HelpLink, String)] = [
        (.faqs, "https://github.com/christiancuri/gnative#readme"),
        (.feedback, "https://github.com/christiancuri/gnative/issues/new"),
        (.support, "https://github.com/christiancuri/gnative/issues"),
        (.acknowledgements, "https://github.com/christiancuri/gnative/blob/main/LICENSE"),
    ]
}
