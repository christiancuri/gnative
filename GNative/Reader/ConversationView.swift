import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// An account the reply can be sent from.
struct ReplyFromOption: Identifiable, Hashable {
    var id: AccountID
    var name: String
    var tint: AccountTint
}

/// Measures of the conversation column (design 01, 02, 60).
enum ReaderMetrics {
    /// Width of the gutter that carries the line and the avatars.
    static let gutter: CGFloat = 60
    /// Distance from the reader edge to the centre of the line.
    static let lineCentre: CGFloat = 33
    static let avatar: CGFloat = 32
    static let trailing: CGFloat = 20
    static let collapsedHeight: CGFloat = 40
}

/// The conversation of the reader: subject and chips, the line with its avatars, collapsed messages, the open card,
/// suggestions and the reply box. The window around it (main window column or message window) supplies the toolbar.
struct ConversationView: View {
    @Bindable var model: ConversationViewModel
    let tint: AccountTint
    let fromOptions: [ReplyFromOption]
    var onSelectKey: (ThreadKey) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .top) {
            switch model.phase {
            case .none:
                EmptyView()
            case .loading:
                ReaderStateView.loading
            case .failed:
                ReaderStateView.failed { model.retryLoad() }
            case let .loaded(content):
                loaded(content)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GNToken.bgSurface.color)
        .background(shortcuts)
    }

    private func loaded(_ content: ConversationContent) -> some View {
        VStack(spacing: 0) {
            if model.isFinding { FindBar(model: model) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ConversationHeader(model: model, content: content, tint: tint)
                    if let banner = LoginCodeBanner.latest(in: content.messages) {
                        LoginCodeBannerView(banner: banner, now: model.now, tint: tint, key: model.currentKey) { model.perform($0) }
                            .padding(.leading, 23)
                            .padding(.trailing, ReaderMetrics.trailing)
                            .padding(.bottom, 14)
                    }
                    SummaryCard(model: model, tint: tint)
                    rows(content)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.automatic)
        }
    }

    @ViewBuilder
    private func rows(_ content: ConversationContent) -> some View {
        let entries = model.entries
        let line = ConversationLayout.line(rowCount: entries.count, reply: model.replyState, isNewDraft: model.isNewDraft)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let above: LineStyle? = index == 0 ? nil : line[index - 1]
                let below = line[index]
                switch entry {
                case let .message(id, display):
                    if let message = model.message(id), message.isDraft, !model.isNewDraft {
                        DraftMessageRow(model: model, message: message, tint: tint, above: above, below: below)
                    } else if let message = model.message(id) {
                        MessageRow(model: model, content: content, message: message, display: display, tint: tint, above: above, below: below)
                    }
                case let .earlier(hidden, participants, range):
                    EarlierRow(count: hidden.count, participants: participants, range: range, tint: tint, above: above, below: below) {
                        model.expandEarlier()
                    }
                }
            }
            ReplyArea(model: model, content: content, tint: tint, fromOptions: fromOptions, line: line.last ?? .dashed)
        }
    }

    /// Hidden buttons that carry the reader shortcuts: Find (⌘F), zoom (⌘+, ⌘−, ⌘0).
    private var shortcuts: some View {
        ZStack {
            Button("Find") { model.toggleFind() }.keyboardShortcut("f", modifiers: .command)
            Button("Zoom In") { model.zoomIn() }.keyboardShortcut("+", modifiers: .command)
            Button("Zoom In") { model.zoomIn() }.keyboardShortcut("=", modifiers: .command)
            Button("Zoom Out") { model.zoomOut() }.keyboardShortcut("-", modifiers: .command)
            Button("Actual Size") { model.resetZoom() }.keyboardShortcut("0", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Header

/// Subject 22/600, chips and the "N messages since …" text, and the snooze strip.
struct ConversationHeader: View {
    let model: ConversationViewModel
    let content: ConversationContent
    let tint: AccountTint

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(content.subject)
                .font(GNFont.subject)
                .foregroundStyle(GNToken.text.color)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                GNChip(content.accountName, dot: tint)
                GNChip(content.mailbox)
                ForEach(content.labels) { label in LabelChip(label: label) }
                let count = ConversationFormatting.messageCountText(content.messages, now: model.now, calendar: model.calendar)
                if !count.isEmpty {
                    Text(count).font(GNFont.control).foregroundStyle(GNToken.text3.color).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if let until = content.snoozedUntil {
                SnoozeStrip(text: ConversationFormatting.snoozeText(until, calendar: model.calendar)) { model.unsnooze() }
            }
        }
        .padding(.leading, 23)
        .padding(.trailing, ReaderMetrics.trailing)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
}

/// Label chip: square dot in the label colour (account chips use a round one).
struct LabelChip: View {
    let label: ConversationChip

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(label.colorHex.flatMap(GNRGB.init(hex:)).map { Color(nsColor: $0.nsColor) } ?? GNToken.text3.color)
                .frame(width: 8, height: 8)
            Text(label.title).font(GNFont.control).foregroundStyle(GNToken.text2.color)
        }
        .padding(.horizontal, 9)
        .frame(height: GNSize.chip)
        .background(GNToken.bgRaised.color, in: Capsule())
        .overlay(Capsule().strokeBorder(GNToken.border.color))
    }
}

struct SnoozeStrip: View {
    let text: String
    let onUnsnooze: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "alarm").font(.system(size: 13)).foregroundStyle(GNToken.accA.color)
            Text(text).font(GNFont.control).foregroundStyle(GNToken.text.color)
            Text("·").foregroundStyle(GNToken.text3.color)
            Button("Unsnooze", action: onUnsnooze)
                .buttonStyle(.plain)
                .font(GNFont.control)
                .foregroundStyle(GNToken.accN.color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

// MARK: Find

/// ⌘F: search in the open messages, Return for the next match.
struct FindBar: View {
    @Bindable var model: ConversationViewModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(GNToken.text3.color)
            TextField("Find in conversation", text: $model.findText)
                .textFieldStyle(.plain)
                .font(GNFont.control)
                .focused($focused)
                .onSubmit { Task { await model.findNext() } }
            if model.findMiss {
                Text("No matches").font(GNFont.hint).foregroundStyle(GNToken.danger.color)
            }
            GNIconButton("chevron.up", label: "Previous Match") { Task { await model.findNext(backwards: true) } }
            GNIconButton("chevron.down", label: "Next Match") { Task { await model.findNext() } }
            Button("Done") { model.toggleFind() }.buttonStyle(GNSecondaryButtonStyle())
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(GNToken.bgSide.color)
        .overlay(alignment: .bottom) { Rectangle().fill(GNToken.border.color).frame(height: 1) }
        .onAppear { focused = true }
    }
}

// MARK: States

@MainActor
enum ReaderStateView {
    static var loading: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("Loading conversation…").font(GNFont.control).foregroundStyle(GNToken.text3.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func failed(retry: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 22)).foregroundStyle(GNToken.danger.color)
            Text("Couldn’t read this conversation.").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text("Check your connection and try again.").font(GNFont.control).foregroundStyle(GNToken.text3.color)
            Button("Try Again", action: retry).buttonStyle(GNSecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
