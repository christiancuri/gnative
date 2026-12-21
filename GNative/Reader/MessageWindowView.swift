import GNCore
import GNDesign
import SwiftUI

/// Identifies the conversation of a message window (`WindowGroup(for:)` needs a `Codable` value; `ThreadKey` is not).
struct ConversationWindowID: Codable, Hashable {
    var accountID: String
    var threadID: String

    init(_ key: ThreadKey) {
        accountID = key.accountID.rawValue
        threadID = key.threadID
    }

    var key: ThreadKey { ThreadKey(accountID: AccountID(accountID), threadID: threadID) }
}

/// The message window (760×860): the same reader as the main window, with the toolbar in its own header:
/// Archive, Snooze, Move, Label, Trash · Star, ⋯ on the left, Reply, Reply All and Forward on the right.
struct MessageWindowView: View {
    let model: MainWindowModel
    let id: ConversationWindowID
    @State private var conversation: ConversationViewModel

    init(model: MainWindowModel, id: ConversationWindowID, conversation: ConversationViewModel? = nil) {
        self.model = model
        self.id = id
        _conversation = State(initialValue: conversation ?? ConversationViewModel(
            provider: model.conversations, calendar: model.calendar, clock: { [model] in model.now }
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ConversationView(model: conversation, tint: model.tintFor(id.key.accountID), fromOptions: fromOptions)
        }
        .frame(minWidth: 560, minHeight: 480)
        .background(GNToken.bgSurface.color)
        .ignoresSafeArea()
        .onChange(of: model.darkMessageBackgrounds, initial: true) { _, value in conversation.darkBackgrounds = value }
        .onChange(of: model.messageZoom, initial: true) { _, value in conversation.baseZoom = value }
        .task {
            if model.accounts.isEmpty { await model.loadAll() }
            conversation.isOffline = model.isOffline
            conversation.show(id.key)
        }
    }

    private var fromOptions: [ReplyFromOption] {
        model.accounts.map { ReplyFromOption(id: $0.id, name: $0.name, tint: model.tintFor($0.id)) }
    }

    private var lastMessageID: String? { conversation.content?.messages.last?.id }

    private var header: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                // Room for the traffic lights (hidden title bar).
                Color.clear.frame(width: 70, height: 1)
                ConversationActionGroup(model: model, key: id.key, targets: [id.key])
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    replyButton("arrowshape.turn.up.left", "Reply") { conversation.reply(to: $0, all: false) }
                    replyButton("arrowshape.turn.up.left.2", "Reply All") { conversation.reply(to: $0, all: true) }
                    replyButton("arrowshape.turn.up.right", "Forward") { conversation.forward($0) }
                }
                .padding(.horizontal, 4)
                .frame(height: 38)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func replyButton(_ symbol: String, _ label: String, action: @escaping (String) -> Void) -> some View {
        GNIconButton(symbol, label: label) { if let lastMessageID { action(lastMessageID) } }
            .disabled(lastMessageID == nil)
    }
}
