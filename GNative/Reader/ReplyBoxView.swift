import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Rows after the last message: suggestions and the reply box, with the last stretch of the line and its node.
struct ReplyArea: View {
    @Bindable var model: ConversationViewModel
    let content: ConversationContent
    let tint: AccountTint
    let fromOptions: [ReplyFromOption]
    let line: LineStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.suggestions.isEmpty, model.replyText.isEmpty, !model.isNewDraft {
                HStack(alignment: .top, spacing: 0) {
                    LineGutter(tint: tint, above: line, below: line, nodeTop: 0) { Color.clear }
                    SuggestionChips(model: model, suggestions: model.suggestions)
                        .padding(.vertical, 10)
                        .padding(.trailing, ReaderMetrics.trailing)
                }
            }
            HStack(alignment: .top, spacing: 0) {
                LineGutter(tint: tint, above: line, below: nil, nodeTop: 14) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: 13))
                        .foregroundStyle(tint.color)
                        .frame(width: ReaderMetrics.avatar, height: ReaderMetrics.avatar)
                        .overlay(Circle().strokeBorder(tint.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                }
                ReplyBox(model: model, content: content, tint: tint, fromOptions: fromOptions)
                    .padding(.top, 4)
                    .padding(.trailing, ReaderMetrics.trailing)
            }
        }
    }
}

/// Quick replies plus "More ideas" (the text comes from GNAI later; fixtures for now).
struct SuggestionChips: View {
    let model: ConversationViewModel
    let suggestions: [String]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(suggestions, id: \.self) { text in
                Button { model.applySuggestion(text) } label: {
                    Text(text)
                        .font(GNFont.control)
                        .foregroundStyle(GNToken.text.color)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .overlay(Capsule().strokeBorder(GNToken.border.color))
                }
                .buttonStyle(.plain)
            }
            Button {
                if let key = model.currentKey { model.perform(.moreIdeas(key)) }
                model.refreshSuggestions(more: true)
            } label: {
                Label("More ideas", systemImage: "sparkles")
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text2.color)
                    .padding(.horizontal, 8)
                    .frame(height: 32)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }
}

/// The reply box: field, From picker, Draft with AI, attachment and the round Send in the account colour.
/// States: focused (account-colour border), failed (danger border, message and Retry), offline (sends later).
struct ReplyBox: View {
    @Bindable var model: ConversationViewModel
    let content: ConversationContent
    let tint: AccountTint
    let fromOptions: [ReplyFromOption]
    @FocusState private var focused: Bool

    private var placeholder: String {
        let target = model.replyAll ? "all" : (content.replyTarget?.firstName ?? "")
        return target.isEmpty ? "Reply…" : "Reply to \(target)…"
    }

    private var borderColor: Color {
        switch model.progress {
        case .failed: GNToken.danger.color
        default: focused || model.isReplyFocused && !model.replyText.isEmpty ? tint.color : GNToken.border.color
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isReplyFocused || !model.replyText.isEmpty { recipientsRow }
            TextField(placeholder, text: $model.replyText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(GNFont.body)
                .foregroundStyle(GNToken.text.color)
                .lineLimit(1...12)
                .focused($focused)
                .disabled(model.progress == .sending)
                .onChange(of: focused) { _, value in model.isReplyFocused = value || !model.replyText.isEmpty }
                .accessibilityLabel(placeholder)
            toolbar
            if model.progress == .failed { failure }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 12))
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderColor == GNToken.border.color ? 1 : 2)
        )
        .onChange(of: model.isReplyFocused) { _, value in if value { focused = true } }
    }

    private var recipientsRow: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Reply") { model.replyAll = false }
                Button("Reply All") { model.replyAll = true }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.replyAll ? "arrowshape.turn.up.left.2" : "arrowshape.turn.up.left").font(.system(size: 12))
                    Text(model.replyAll ? "Reply all" : "Reply").font(GNFont.control)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(GNToken.text.color)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            ForEach(model.replyAll ? content.replyAllNames : (content.replyTarget.map { [$0.displayName] } ?? []), id: \.self) { name in
                Text(name)
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .overlay(Capsule().strokeBorder(GNToken.border.color))
            }
            Spacer(minLength: 0)
            Text("Cc  Bcc").font(GNFont.control).foregroundStyle(GNToken.text3.color)
            GNIconButton("arrow.up.left.and.arrow.down.right", label: "Pop Out") { model.popOutReply() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            fromPicker
            Button { if let key = model.currentKey { model.perform(.draftWithAI(key)) } } label: {
                Label("Draft with AI", systemImage: "sparkles").font(GNFont.control).foregroundStyle(GNToken.text2.color)
            }
            .buttonStyle(.plain)
            GNIconButton("paperclip", label: "Attach a File") {}
            Spacer(minLength: 8)
            if model.replyState == .queuedOffline {
                Text("sends when you’re back online").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            if model.progress == .editing && model.replyText.isEmpty && !focused {
                Text("⌘↵").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
            }
            sendButton
        }
    }

    @ViewBuilder
    private var sendButton: some View {
        if model.progress == .sending {
            ProgressView().controlSize(.small).frame(width: GNSize.sendButton, height: GNSize.sendButton)
        } else if model.replyText.isEmpty {
            // Nothing to send yet: same look, the action ignores the empty text.
            GNSendButton(tint: tint) { model.sendReply() }
                .keyboardShortcut(.return, modifiers: .command)
        } else {
            GNSendButton(tint: tint, title: model.isOffline ? "Queue" : "Send") { model.sendReply() }
                .keyboardShortcut(.return, modifiers: .command)
        }
    }

    private var currentFrom: ReplyFromOption? {
        fromOptions.first { $0.id == (model.fromAccount ?? model.currentKey?.accountID) } ?? fromOptions.first
    }

    private var fromPicker: some View {
        Menu {
            ForEach(fromOptions) { option in
                Button(option.name) { model.fromAccount = option.id }
            }
        } label: {
            HStack(spacing: 8) {
                Circle().fill((currentFrom?.tint ?? tint).color).frame(width: 8, height: 8)
                Text("From \(currentFrom?.name ?? content.accountName)").font(GNFont.control).foregroundStyle(GNToken.text.color)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(GNToken.text3.color)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Send from")
    }

    private var failure: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(GNToken.danger.color)
            Text("Couldn’t send the reply.").font(GNFont.control).foregroundStyle(GNToken.danger.color)
            Button("Retry") { model.sendReply() }
                .buttonStyle(.plain)
                .font(GNFont.control)
                .foregroundStyle(GNToken.text.color)
                .underline()
            Spacer(minLength: 0)
        }
    }
}
