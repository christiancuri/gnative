import GNCore
import GNDesign
import SwiftUI

/// Reader column placeholder: SW-32 delivers the conversation. Shows the "No Message Selected" state.
struct ReaderPlaceholderView: View {
    let model: MainWindowModel

    var body: some View {
        VStack(spacing: 14) {
            if let focused = model.selection.focused, model.selection.selected.count == 1,
               let row = model.selection.rows.first(where: { $0.key == focused }) {
                Text(row.subject).font(GNFont.subject).foregroundStyle(GNToken.text.color).multilineTextAlignment(.center)
                Text("The conversation view arrives with SW-32.").font(GNFont.control).foregroundStyle(GNToken.text3.color)
            } else if model.selection.selected.count > 1 {
                Text("\(model.selection.selected.count) Conversations Selected").font(GNFont.title).foregroundStyle(GNToken.text.color)
            } else {
                emptyState
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GNToken.bgSurface.color)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            HStack(spacing: -10) {
                ForEach(Array(model.accounts.prefix(3).enumerated()), id: \.offset) { _, account in
                    Circle()
                        .strokeBorder(model.tintFor(account.id).color, lineWidth: 2)
                        .frame(width: 34, height: 34)
                        .background(GNToken.bgSurface.color, in: Circle())
                }
            }
            Text(model.isSearching ? "No Thread Selected" : "No Message Selected")
                .font(GNFont.title)
                .foregroundStyle(GNToken.text2.color)
        }
    }
}
