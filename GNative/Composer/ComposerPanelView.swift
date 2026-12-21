import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// The composer in the right pane (HANDOFF §3.4): header, From cards side by side in each account colour, then the
/// message card with a dashed line from the account to the send node.
struct ComposerPanelView: View {
    @Bindable var model: ComposerModel
    let session: ComposerSession
    let hub: ComposerHub
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    @State private var templatesOpen = false
    @State private var laterOpen = false

    private var tint: AccountTint { hub.tint(of: model) }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                ComposerGutter(tint: tint, initials: String(model.from.accountName.prefix(1)).uppercased())
                    .padding(.top, 2)
                    .padding(.bottom, 16)
                VStack(spacing: 12) {
                    fromCards
                    card
                }
                .padding(.trailing, 24)
                .padding(.bottom, 16)
            }
            .frame(maxHeight: .infinity)
        }
        .background(GNToken.bgSurface.color)
        .onAppear { session.start(); session.apply(theme: .tokens(scheme, surface: .bgInset)) }
        .onChange(of: scheme) { _, value in session.apply(theme: .tokens(value, surface: .bgInset)) }
        .onChange(of: model.signatureRevision) { session.syncSignature() }
        .onChange(of: session.templatesRequest) { templatesOpen = true }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text(model.draftStatusText()).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            Spacer(minLength: 8)
            GNIconButton("arrow.up.left.and.arrow.down.right", label: "Pop Out") {
                openWindow(id: ComposerHub.windowSceneID, value: hub.popOut(model))
            }
            GNIconButton("xmark", label: "Close") { hub.closePanel(discard: false) }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var title: String {
        switch model.mode {
        case .new: "New message"
        case .reply: "Reply"
        case .replyAll: "Reply all"
        case .forward: "Forward"
        }
    }

    // MARK: From

    private var fromCards: some View {
        HStack(spacing: 10) {
            ForEach(model.senders.filter { !$0.isAlias }) { sender in
                fromCard(sender)
            }
        }
    }

    private func fromCard(_ sender: ComposerSender) -> some View {
        let selected = sender.accountID == model.accountID
        let color = hub.main.tintFor(sender.accountID)
        let current = selected ? model.from : sender
        return Button { if !selected { model.from = sender } } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle().fill(color.color).frame(width: 8, height: 8)
                    Text(selected ? "Send from \(sender.accountName)" : sender.accountName)
                        .font(GNFont.control)
                        .foregroundStyle(GNToken.text.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(color.color) }
                }
                Text(current.email).font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous)
                    .strokeBorder(selected ? color.color : GNToken.border.color, lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send from \(sender.accountName)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Card

    private var card: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                RecipientField(label: "To", addresses: $model.to, contacts: hub.contacts, tint: tint) {
                    HStack(spacing: 10) {
                        if !model.showsCc { Button("Cc") { model.showsCc = true }.buttonStyle(.plain) }
                        if !model.showsBcc { Button("Bcc") { model.showsBcc = true }.buttonStyle(.plain) }
                    }
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text3.color)
                }
                if model.showsCc {
                    RecipientField(label: "Cc", addresses: $model.cc, contacts: hub.contacts, tint: tint) { EmptyView() }
                }
                if model.showsBcc {
                    RecipientField(label: "Bcc", addresses: $model.bcc, contacts: hub.contacts, tint: tint) { EmptyView() }
                }
                Divider().overlay(GNToken.border.color)
                HStack(spacing: 8) {
                    Text("Subject").font(GNFont.control).foregroundStyle(GNToken.text3.color).frame(width: 52, alignment: .leading)
                    TextField("", text: $model.subject)
                        .textFieldStyle(.plain)
                        .font(GNFont.control)
                        .foregroundStyle(GNToken.text.color)
                        .accessibilityLabel("Subject")
                }
                .frame(height: 34)
                Divider().overlay(GNToken.border.color)
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .zIndex(1)
            ComposerEditorView(controller: session.controller)
                .frame(minHeight: 160, maxHeight: .infinity)
                .dropDestination(for: URL.self) { urls, _ in
                    session.attach(urls)
                    return !urls.isEmpty
                }
            VStack(alignment: .leading, spacing: 10) {
                ComposerAttachmentChips(model: model, session: session)
                if model.isAIBarOpen { ComposerAIBar(model: model, session: session, tint: tint) }
                toolbar
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
        .frame(maxHeight: .infinity)
    }

    /// The full bar when the pane is wide, the compact one (icons, "Send") when it is narrow.
    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            toolbar(compact: false)
            toolbar(compact: true)
        }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: 6) {
            if session.showsFormatBar { ComposerFormatBar(session: session, compact: true) }
            GNIconButton("paperclip", label: "Attach a File") { session.chooseFiles() }
            GNIconButton("doc.text", label: "Templates", isActive: templatesOpen) { templatesOpen.toggle() }
                .popover(isPresented: $templatesOpen, arrowEdge: .top) { TemplatesPopover(model: model, session: session) { templatesOpen = false } }
            if compact {
                GNIconButton("sparkles", label: "Draft with AI", isActive: model.isAIBarOpen) { session.openAIBar() }
                    .keyboardShortcut("j", modifiers: .command)
            } else {
                Button { session.openAIBar() } label: {
                    Label("Draft with AI", systemImage: "sparkles").font(GNFont.control).foregroundStyle(GNToken.text2.color).lineLimit(1).fixedSize()
                }
                .buttonStyle(.plain)
                .keyboardShortcut("j", modifiers: .command)
                .help("Draft with AI (⌘J)")
                .padding(.leading, 6)
                SignatureMenu(model: model, showsLabel: false).padding(.leading, 4)
            }
            Spacer(minLength: 8)
            if let schedule = model.schedule, !compact {
                Text(ComposerHub.dayText(schedule, calendar: model.calendar)).font(GNFont.hint).foregroundStyle(GNToken.text2.color).lineLimit(1)
            }
            GNIconButton("trash", label: "Discard Draft") { hub.discard(model) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .help("Discard Draft (⇧⌘D)")
            GNIconButton("clock", label: "Send Later", isActive: laterOpen || model.schedule != nil) { laterOpen.toggle() }
                .popover(isPresented: $laterOpen, arrowEdge: .top) { SendLaterPopover(model: model, tint: tint) { laterOpen = false } }
            GNSendButton(tint: tint, title: compact ? "Send" : model.sendTitle) { hub.send(model) }
                .keyboardShortcut(.return, modifiers: .command)
                .opacity(model.canSend ? 1 : 0.5)
        }
    }
}
