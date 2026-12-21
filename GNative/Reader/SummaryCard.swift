import GNAI
import GNDesign
import SwiftUI

/// The AI summary of the conversation ("Summarize" in ⋯): a card above the messages with the highlights marked.
struct SummaryCard: View {
    let model: ConversationViewModel
    let tint: AccountTint
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch model.summary {
        case .none:
            EmptyView()
        case .loading:
            card {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Summarizing…").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                }
            }
        case let .text(text):
            card {
                Text(attributed(text)).font(GNFont.body).foregroundStyle(GNToken.text.color).textSelection(.enabled)
            }
        case .failed:
            card { Text("Couldn’t summarize this conversation.").font(GNFont.control).foregroundStyle(GNToken.danger.color) }
        case .needsSetup:
            card {
                HStack(spacing: 10) {
                    Text("Set up an AI provider to summarize conversations.").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                    Button("Set up AI…") { openAISettings(openWindow) }.buttonStyle(GNSecondaryButtonStyle())
                }
            }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(tint.color)
            content()
            Spacer(minLength: 0)
            Button { model.setSummary(.none) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(GNToken.text3.color)
                .accessibilityLabel("Close summary")
        }
        .padding(14)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
        .padding(.leading, 23)
        .padding(.trailing, ReaderMetrics.trailing)
        .padding(.bottom, 14)
    }

    /// The summary marks highlights; they become bold.
    private func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        for segment in AITasks.splitHighlights(text) {
            var piece = AttributedString(segment.text)
            if segment.highlighted { piece.font = GNFont.title }
            result += piece
        }
        return result
    }
}
