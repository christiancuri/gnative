import GNCore
import GNDesign
import GNWeb
import SwiftUI

extension LineStyle {
    var designStyle: ConversationLine.Style { self == .solid ? .solid : .dashed }
}

/// The left column of a row: the 2 pt account-colour line, with a 32 pt node (avatar) on top of it that has a
/// cut-out in the background colour. `nodeTop` is where the node sits inside the row.
struct LineGutter<Node: View>: View {
    let tint: AccountTint
    let above: LineStyle?
    let below: LineStyle?
    let nodeTop: CGFloat
    @ViewBuilder var node: Node

    private let cutout: CGFloat = 3

    var body: some View {
        let centre = nodeTop + ReaderMetrics.avatar / 2
        // The overlay does not take part in the layout, so the gutter is exactly `gutter` wide.
        Color.clear
            .frame(width: ReaderMetrics.gutter)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topLeading) { content(centre: centre) }
    }

    private func content(centre: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if let above {
                ConversationLine(tint: tint, style: above.designStyle)
                    .frame(height: centre)
                    .offset(x: ReaderMetrics.lineCentre - ConversationLine.width / 2)
            }
            if let below {
                ConversationLine(tint: tint, style: below.designStyle)
                    .frame(maxHeight: .infinity)
                    .padding(.top, centre)
                    .offset(x: ReaderMetrics.lineCentre - ConversationLine.width / 2)
            }
            node
                .frame(width: ReaderMetrics.avatar, height: ReaderMetrics.avatar)
                .conversationLineCutout(gap: cutout)
                .offset(x: ReaderMetrics.lineCentre - ReaderMetrics.avatar / 2 - cutout, y: nodeTop - cutout)
        }
        .frame(width: ReaderMetrics.gutter, alignment: .topLeading)
    }
}

/// Avatar of a message sender, scaled to the 32 pt of the conversation line.
struct MessageAvatar: View {
    let message: ConversationMessage
    let tint: AccountTint

    var body: some View {
        SenderAvatar(
            message.sender.isMe || message.isUnread ? .unread : .read, tint: tint, initials: message.sender.initials,
            image: message.avatarURL.flatMap { NSImage(contentsOf: $0) }.map { Image(nsImage: $0) }
        )
            .scaleEffect(ReaderMetrics.avatar / SenderAvatar.size)
            .frame(width: ReaderMetrics.avatar, height: ReaderMetrics.avatar)
    }
}

/// A message row: 40 pt collapsed or open card.
struct MessageRow: View {
    let model: ConversationViewModel
    let content: ConversationContent
    let message: ConversationMessage
    let display: MessageDisplay
    let tint: AccountTint
    let above: LineStyle?
    let below: LineStyle?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            LineGutter(tint: tint, above: above, below: below, nodeTop: display == .card ? 12 : 4) {
                MessageAvatar(message: message, tint: tint)
            }
            switch display {
            case .collapsed:
                CollapsedMessage(model: model, message: message)
            case .card:
                MessageCard(model: model, content: content, message: message, tint: tint)
                    .padding(.vertical, 5)
                    .padding(.trailing, ReaderMetrics.trailing)
            }
        }
    }
}

/// A reply draft of mine inside the thread: one line with a yellow "Draft" tag and what I wrote (never the quoted original).
/// Click puts the text in the reply box below and focuses it.
struct DraftMessageRow: View {
    let model: ConversationViewModel
    let message: ConversationMessage
    let tint: AccountTint
    let above: LineStyle?
    let below: LineStyle?
    @State private var hovering = false

    private var text: String { message.snippet.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            LineGutter(tint: tint, above: above, below: below, nodeTop: 4) { MessageAvatar(message: message, tint: tint) }
            Button { model.openDraft(message.id) } label: {
                HStack(spacing: 12) {
                    Text("Draft")
                        .font(GNFont.hint.weight(.medium))
                        .foregroundStyle(GNToken.accA.color)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(GNToken.accA.color))
                        .fixedSize()
                    Text(text.isEmpty ? "Empty draft" : text)
                        .font(GNFont.body)
                        .foregroundStyle(text.isEmpty ? GNToken.text3.color : GNToken.text2.color)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "square.and.pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(GNToken.text3.color)
                }
                .padding(.trailing, ReaderMetrics.trailing)
                .frame(height: ReaderMetrics.collapsedHeight)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(hovering ? GNToken.bgHover.color.opacity(0.35) : .clear)
            .onHover { hovering = $0 }
            .accessibilityLabel("Draft: \(text.isEmpty ? "empty" : text)")
            .accessibilityHint("Opens the draft in the reply box")
        }
    }
}

/// Collapsed message: name, snippet, date. Click opens it.
struct CollapsedMessage: View {
    let model: ConversationViewModel
    let message: ConversationMessage
    @State private var hovering = false

    var body: some View {
        Button { model.toggleOpen(message.id) } label: {
            HStack(spacing: 14) {
                Text(message.sender.displayName)
                    .font(message.isUnread ? GNFont.senderUnread : GNFont.title)
                    .foregroundStyle(GNToken.text.color)
                    .lineLimit(1)
                    .fixedSize()
                Text(message.snippet)
                    .font(GNFont.body)
                    .foregroundStyle(GNToken.text3.color)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(ConversationFormatting.messageDate(message.date, now: model.now, calendar: model.calendar))
                    .font(GNFont.mono)
                    .foregroundStyle(GNToken.text3.color)
                    .fixedSize()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(GNToken.text3.color)
            }
            .padding(.trailing, ReaderMetrics.trailing)
            .frame(height: ReaderMetrics.collapsedHeight)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(hovering ? GNToken.bgHover.color.opacity(0.35) : .clear)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(message.sender.displayName), \(message.snippet)")
        .accessibilityHint("Opens the message")
    }
}

/// "Show N earlier messages" with a dashed numbered node on the line.
struct EarlierRow: View {
    let count: Int
    let participants: String
    let range: String
    let tint: AccountTint
    let above: LineStyle?
    let below: LineStyle?
    let onShow: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            LineGutter(tint: tint, above: above, below: below, nodeTop: 4) {
                Text("\(count)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(tint.color)
                    .frame(width: ReaderMetrics.avatar, height: ReaderMetrics.avatar)
                    .overlay(Circle().strokeBorder(tint.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
            }
            HStack(spacing: 14) {
                Button(action: onShow) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.and.down.text.horizontal").font(.system(size: 13))
                        Text("Show \(count) earlier messages").font(GNFont.title).lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(GNToken.text.color)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(GNToken.bgRaised.color, in: Capsule())
                    .overlay(Capsule().strokeBorder(GNToken.border.color))
                }
                .buttonStyle(.plain)
                Text(participants).font(GNFont.body).foregroundStyle(GNToken.text3.color).lineLimit(1)
                Spacer(minLength: 8)
                Text(range).font(GNFont.mono).foregroundStyle(GNToken.text3.color).lineLimit(1).fixedSize()
            }
            .padding(.trailing, ReaderMetrics.trailing)
            .frame(height: ReaderMetrics.collapsedHeight)
        }
    }
}

// MARK: Card

/// The open message: header, body, attachments. Radius 12, padding 14/18/18/18.
struct MessageCard: View {
    let model: ConversationViewModel
    let content: ConversationContent
    let message: ConversationMessage
    let tint: AccountTint
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.detailsOpen.contains(message.id) { details.padding(.top, 8) }
            MessageBodyView(model: model, message: message, index: index)
                .padding(.top, 16)
            if message.quotedHTML != nil || message.quotedText != nil { quoteToggle.padding(.top, 8) }
            if message.loginCode != nil || message.unsubscribe != nil { extras.padding(.top, 10) }
            if !message.attachments.isEmpty {
                AttachmentsView(model: model, message: message).padding(.top, 14)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 18, trailing: 18))
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
        .onHover { hovering = $0 }
    }

    private var index: Int { content.messages.firstIndex { $0.id == message.id } ?? 0 }

    /// "•••" under the body: shows or hides the quoted part of the message.
    private var quoteToggle: some View {
        Button { model.toggleQuote(message.id) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GNToken.text2.color)
                .frame(width: 34, height: 20)
                .background(GNToken.bgInset.color, in: Capsule())
                .overlay(Capsule().strokeBorder(GNToken.border.color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.quoteOpen.contains(message.id) ? "Hide quoted text" : "Show quoted text")
    }

    /// The login-code pill and the unsubscribe link of mailing-list messages.
    private var extras: some View {
        HStack(spacing: 10) {
            if let code = message.loginCode {
                Button { model.perform(.copyCode(code)) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "key").font(.system(size: 12))
                        Text(code).font(GNFont.mono)
                        Text("Copy").font(GNFont.control).foregroundStyle(GNToken.text3.color)
                    }
                    .foregroundStyle(GNToken.text.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(GNToken.bgInset.color, in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.color))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy sign-in code \(code)")
            }
            if message.unsubscribe != nil, let key = model.currentKey {
                Button("Unsubscribe") { model.perform(.unsubscribe(key, messageID: message.id)) }
                    .buttonStyle(GNSecondaryButtonStyle())
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Button { model.toggleOpen(message.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(message.sender.displayName).font(GNFont.title).foregroundStyle(GNToken.text.color)
                        if !message.sender.isMe {
                            Text(message.sender.email).font(GNFont.control).foregroundStyle(GNToken.text3.color).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Collapses the message")
                Button { model.toggleDetails(message.id) } label: {
                    HStack(spacing: 4) {
                        Text(ConversationFormatting.recipientSummary(to: message.to, cc: message.cc))
                        Image(systemName: model.detailsOpen.contains(message.id) ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text3.color)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            Text(ConversationFormatting.messageDate(message.date, now: model.now, calendar: model.calendar))
                .font(GNFont.mono)
                .foregroundStyle(GNToken.text3.color)
                .fixedSize()
                .padding(.top, 3)
            actions
        }
    }

    /// Reply and ⋯ are always there; star, reply all and forward appear on hover (or when starred).
    private var actions: some View {
        HStack(spacing: 2) {
            if hovering || message.isStarred {
                GNIconButton(message.isStarred ? "star.fill" : "star", label: message.isStarred ? "Unstar" : "Star", isActive: message.isStarred) {
                    model.toggleStar(message.id)
                }
            }
            if hovering {
                GNIconButton("arrowshape.turn.up.left.2", label: "Reply All") { model.reply(to: message.id, all: true) }
                GNIconButton("arrowshape.turn.up.right", label: "Forward") { model.forward(message.id) }
            }
            GNIconButton("arrowshape.turn.up.left", label: "Reply") { model.reply(to: message.id, all: false) }
            moreMenu
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("Mark Unread from Here") { send { .markUnreadFromHere($0, messageID: message.id) } }
            Button("Show Original") { send { .showOriginal($0, messageID: message.id) } }
            Button("Print Message") { send { .printMessage($0, messageID: message.id) } }
            if message.html != nil {
                Button(model.isOnPaper(message.id) ? "View in Dark" : "View in Light") { model.toggleLook(for: message.id) }
            }
            Button("Download Attachments") { send { .downloadAttachments($0, messageID: message.id) } }
                .disabled(message.attachments.isEmpty)
            Divider()
            Button("Trash Message", role: .destructive) { send { .trashMessage($0, messageID: message.id) } }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14))
                .foregroundStyle(GNToken.text2.color)
                .frame(width: GNSize.iconButton, height: GNSize.iconButton)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More")
    }

    private func send(_ make: (ThreadKey) -> ConversationIntent) {
        model.perform(make(content.key))
    }

    private var details: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 3) {
            detailRow("From", ["\(message.sender.displayName) <\(message.sender.email)>"])
            detailRow("To", message.to.map(\.formatted))
            if !message.cc.isEmpty { detailRow("Cc", message.cc.map(\.formatted)) }
            detailRow("Date", [message.date.formatted(date: .complete, time: .shortened)])
        }
        .font(GNFont.hint)
        .textSelection(.enabled)
    }

    private func detailRow(_ title: String, _ values: [String]) -> some View {
        GridRow {
            Text(title).foregroundStyle(GNToken.text3.color).gridColumnAlignment(.trailing)
            Text(values.joined(separator: ", ")).foregroundStyle(GNToken.text2.color)
        }
    }
}

extension ConversationParticipant {
    /// "Name <address>", or only the address.
    var formatted: String { name.isEmpty ? email : "\(name) <\(email)>" }
}
