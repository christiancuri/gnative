#if DEBUG
import GNCore
import GNDesign
import SwiftUI

/// Previews of the conversation reader over fixtures (fictional data), light and dark.
private struct ConversationPreview: View {
    enum Variant {
        case normal
        case replying
        case replyFailed
        case loadFailed
    }

    let account: AccountID
    let thread: String
    let scheme: ColorScheme
    var variant: Variant = .normal
    var tint: AccountTint = AccountPalette.entries[0].tint
    @State private var model = ConversationViewModel(
        provider: FixtureConversationProvider(failing: ["p-fail"], delay: .zero),
        calendar: FixtureDataSource.calendar,
        clock: { FixtureDataSource.now }
    )

    var body: some View {
        ConversationView(model: model, tint: tint, fromOptions: [])
            .frame(width: 760, height: 860)
            .preferredColorScheme(scheme)
            .task {
                await model.load(ThreadKey(accountID: account, threadID: thread))
                switch variant {
                case .normal, .loadFailed:
                    break
                case .replying:
                    model.replyText = "Looks right. One correction: the first delayed delivery was at 14:02."
                    model.isReplyFocused = true
                case .replyFailed:
                    model.replyText = "60 days is fine, thanks."
                    model.sendReply()
                    model.replyDidFinish(success: false)
                }
            }
    }
}

#Preview("Conversation · dark") { ConversationPreview(account: FixtureDataSource.personal, thread: "p-viewing", scheme: .dark) }
#Preview("Conversation · light") { ConversationPreview(account: FixtureDataSource.personal, thread: "p-viewing", scheme: .light) }
#Preview("Long conversation · dark") {
    ConversationPreview(account: FixtureDataSource.nodo, thread: "n-incident", scheme: .dark, variant: .replying, tint: AccountPalette.entries[9].tint)
}
#Preview("Long conversation · light") {
    ConversationPreview(account: FixtureDataSource.nodo, thread: "n-incident", scheme: .light, variant: .replying, tint: AccountPalette.entries[9].tint)
}
#Preview("Remote images blocked · dark") {
    ConversationPreview(account: FixtureDataSource.atelier, thread: "a-logo", scheme: .dark, tint: AccountPalette.entries[3].tint)
}
#Preview("Remote images blocked · light") {
    ConversationPreview(account: FixtureDataSource.atelier, thread: "a-logo", scheme: .light, tint: AccountPalette.entries[3].tint)
}
#Preview("Reply failed · dark") {
    ConversationPreview(account: FixtureDataSource.nodo, thread: "n-contract", scheme: .dark, variant: .replyFailed, tint: AccountPalette.entries[9].tint)
}
#Preview("Reply failed · light") {
    ConversationPreview(account: FixtureDataSource.nodo, thread: "n-contract", scheme: .light, variant: .replyFailed, tint: AccountPalette.entries[9].tint)
}
#Preview("Could not read · dark") {
    ConversationPreview(account: FixtureDataSource.personal, thread: "p-fail", scheme: .dark, variant: .loadFailed)
}
#Preview("Could not read · light") {
    ConversationPreview(account: FixtureDataSource.personal, thread: "p-fail", scheme: .light, variant: .loadFailed)
}
#endif
