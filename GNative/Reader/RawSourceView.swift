import AppKit
import GNCore
import GNDesign
import SwiftUI

/// Identifies the message of a raw source window.
struct RawSourceID: Codable, Hashable {
    var accountID: String
    var messageID: String
    var subject: String

    init(key: ThreadKey, messageID: String, subject: String) {
        accountID = key.accountID.rawValue
        self.messageID = messageID
        self.subject = subject
    }
}

/// "Raw Source": the message exactly as Gmail has it (`messages.get` with `format=raw`), read-only, in a monospaced font.
struct RawSourceView: View {
    static let windowID = "raw-source"
    let model: MainWindowModel
    let id: RawSourceID
    /// Debug captures and previews: shown instead of downloading.
    var previewText: String?
    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case loaded(String)
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 70, height: 1)
                Text(id.subject.isEmpty ? "Raw Source" : id.subject).font(GNFont.title).foregroundStyle(GNToken.text.color).lineLimit(1)
                Spacer(minLength: 8)
                if case let .loaded(text) = phase {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    .buttonStyle(GNSecondaryButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            Rectangle().fill(GNToken.border.color).frame(height: 1)
            content
        }
        .frame(minWidth: 620, minHeight: 420)
        .background(GNToken.bgSurface.color)
        .ignoresSafeArea()
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .failed(text):
            Text(text).font(GNFont.body).foregroundStyle(GNToken.text2.color).frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .loaded(text):
            ScrollView([.vertical, .horizontal]) {
                Text(text)
                    .font(GNFont.mono)
                    .foregroundStyle(GNToken.text.color)
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func load() async {
        if let previewText {
            phase = .loaded(previewText)
            return
        }
        guard let services = model.services else {
            phase = .failed("The original isn’t available with the sample data.")
            return
        }
        do {
            let data = try await services.rawMessage(account: AccountID(id.accountID), messageID: id.messageID)
            phase = .loaded(String(bytes: data, encoding: .utf8) ?? String(bytes: data, encoding: .isoLatin1) ?? "")
        } catch {
            phase = .failed("Couldn’t download the original message. Check your connection and try again.")
        }
    }
}
