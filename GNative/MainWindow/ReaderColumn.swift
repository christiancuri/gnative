import GNCore
import GNDesign
import SwiftUI

extension EnvironmentValues {
    /// Lets a host (captures, previews, SW-33) provide the conversation model the reader column uses.
    @Entry var conversationModel: ConversationViewModel?
}

/// Reader column: a 52 pt header that carries the conversation actions (it replaces the window toolbar),
/// with the Liquid Glass button group, above the conversation (SW-32) or the empty state.
struct ReaderColumn: View {
    let model: MainWindowModel
    @State private var local: ConversationViewModel
    @Environment(\.conversationModel) private var injected
    @Environment(\.composerHub) private var composer
    @Environment(\.openWindow) private var openWindow

    init(model: MainWindowModel) {
        self.model = model
        // SW-33 swaps the fixture provider for the store-backed one.
        _local = State(initialValue: ConversationViewModel(
            provider: model.conversations, calendar: model.calendar, clock: { [model] in model.now }
        ))
    }

    private var conversation: ConversationViewModel { injected ?? local }

    var body: some View {
        Group {
            if let composer, let home = composer.aiHome {
                AIHomeView(home: home, hub: composer)
            } else if let composer, let panel = composer.panel {
                ComposerPanelView(model: panel, session: composer.session(for: panel), hub: composer)
                    .id(panel.id)
            } else {
                VStack(spacing: 0) {
                    header
                    content
                }
            }
        }
        .background(GNToken.bgSurface.color)
        .onAppear { connect() }
        .onChange(of: model.darkMessageBackgrounds, initial: true) { _, value in conversation.darkBackgrounds = value }
        .onChange(of: model.messageZoom, initial: true) { _, value in conversation.baseZoom = value }
        .onChange(of: model.isOffline, initial: true) { _, offline in conversation.isOffline = offline }
    }

    private var targets: [ThreadKey] {
        model.selection.rows.map(\.key).filter { model.selection.selected.contains($0) }
    }

    @ViewBuilder
    private var content: some View {
        if model.selection.selected.count == 1, let focused = model.selection.focused {
            ConversationView(model: conversation, tint: model.tintFor(focused.accountID), fromOptions: fromOptions)
                .task(id: focused) { conversation.show(focused) }
        } else {
            ReaderPlaceholderView(model: model)
                .onAppear { conversation.show(nil) }
        }
    }

    private var fromOptions: [ReplyFromOption] {
        model.accounts.map { ReplyFromOption(id: $0.id, name: $0.name, tint: model.tintFor($0.id)) }
    }

    /// Handles what the reader reports. Only what the fixtures can do is wired; the rest arrives with SW-33 (store)
    /// and SW-40 (composer).
    private func connect() {
        let conversation = conversation
        let actions = ReaderActions(model: model, composer: composer)
        model.activeConversation = conversation
        model.summarizeHandler = { [weak conversation] key in conversation?.perform(.summarize(key)) }
        conversation.suggestionLoader = { [model] content, previous in
            guard let assistant = model.assistant else { return [] }
            return await assistant.suggestions(thread: ReaderActions.transcript(content), previous: previous)
        }
        conversation.onIntent = { [model, composer, openWindow, weak conversation] intent in
            if let conversation, model.services != nil, actions.handle(intent, conversation: conversation) { return }
            switch intent {
            case let .unsnooze(key):
                model.perform(.unsnooze, on: [key])
            case .sendReply:
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    conversation?.replyDidFinish(success: true)
                }
            case .draftWithAI:
                if let conversation { composer?.draftReply(into: conversation) }
            case let .forward(_, messageID):
                if let conversation, let source = composer?.replySource(from: conversation, messageID: messageID) {
                    composer?.compose(mode: .forward, source: source)
                    if let panel = composer?.panel { composer?.attachOriginals(to: panel) }
                }
            case let .popOutReply(_, text):
                if let conversation, let composer, let source = composer.replySource(from: conversation, messageID: nil) {
                    let id = composer.newWindowModel(mode: conversation.replyAll ? .replyAll : .reply, source: source, body: text)
                    conversation.replyText = ""
                    openWindow(id: ComposerHub.windowSceneID, value: id)
                }
            case let .composeTo(address):
                composer?.compose(to: [EmailAddress(email: address)])
            default:
                break
            }
        }
    }

    // MARK: Header

    private var header: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                ConversationActionGroup(model: model, key: model.selection.focused, targets: targets)
                Spacer(minLength: 8)
                Text(positionText).font(GNFont.mono).foregroundStyle(GNToken.text3.color)
                HStack(spacing: 0) {
                    GNIconButton("chevron.up", label: "Previous Conversation") { model.selection.moveFocus(by: -1) }
                    GNIconButton("chevron.down", label: "Next Conversation") { model.selection.moveFocus(by: 1) }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var positionText: String {
        let rows = model.selection.rows
        guard let focused = model.selection.focused, let index = rows.firstIndex(where: { $0.key == focused }) else {
            return rows.isEmpty ? "" : "\(rows.count) threads"
        }
        return "\(index + 1) of \(rows.count)"
    }
}
