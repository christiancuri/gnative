import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// The composer's own window (780×680, resizable): title bar with template, attach, image, draft status, schedule and
/// Send; header with From, Signature, Other address…, To with Cc/Bcc and Subject; format bar with Draft with AI.
struct ComposerWindowView: View {
    @Bindable var model: ComposerModel
    let session: ComposerSession
    let hub: ComposerHub
    var onClose: @MainActor @Sendable () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @State private var templatesOpen = false
    @State private var laterOpen = false
    @State private var otherOpen = false

    private var tint: AccountTint { hub.tint(of: model) }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider().overlay(GNToken.border.color)
            VStack(spacing: 0) {
                header
                formatBar
                if model.isAIBarOpen {
                    ComposerAIBar(model: model, session: session, tint: tint).padding(.horizontal, 16).padding(.bottom, 10)
                }
                HStack(alignment: .top, spacing: 0) {
                    ComposerGutter(tint: tint, initials: String(model.from.accountName.prefix(1)).uppercased())
                        .padding(.top, 4)
                        .padding(.bottom, 14)
                    VStack(spacing: 0) {
                        ComposerEditorView(controller: session.controller)
                            .frame(maxHeight: .infinity)
                            .dropDestination(for: URL.self) { urls, _ in
                                session.attach(urls)
                                return !urls.isEmpty
                            }
                        ComposerAttachmentChips(model: model, session: session).padding(.vertical, model.attachments.isEmpty ? 0 : 10)
                    }
                    .padding(.trailing, 16)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(minWidth: 620, minHeight: 480)
        .background(GNToken.bgSurface.color)
        .ignoresSafeArea()
        .onAppear { session.start(); session.apply(theme: .tokens(scheme)) }
        .onChange(of: scheme) { _, value in session.apply(theme: .tokens(value)) }
        .onChange(of: model.signatureRevision) { session.syncSignature() }
        .onChange(of: session.templatesRequest) { templatesOpen = true }
        .onDisappear { onClose() }
    }

    // MARK: Title bar

    private var titleBar: some View {
        HStack(spacing: 4) {
            Color.clear.frame(width: 70, height: 1) // traffic lights
            GNIconButton("doc.text", label: "Templates", isActive: templatesOpen) { templatesOpen.toggle() }
                .popover(isPresented: $templatesOpen, arrowEdge: .bottom) { TemplatesPopover(model: model, session: session) { templatesOpen = false } }
            GNIconButton("paperclip", label: "Attach a File") { session.chooseFiles() }
            GNIconButton("photo", label: "Insert Image") { session.chooseImage() }
            Spacer(minLength: 8)
            Text(model.draftStatusText(short: true)).font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(.trailing, 6)
            GNIconButton("trash", label: "Discard Draft") { hub.discard(model) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .help("Discard Draft (⇧⌘D)")
            GNIconButton("clock", label: "Send Later", isActive: model.schedule != nil) { laterOpen.toggle() }
            sendButton
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .popover(isPresented: $laterOpen, attachmentAnchor: .point(.topTrailing), arrowEdge: .bottom) {
            SendLaterPopover(model: model, tint: tint) { laterOpen = false }
        }
    }

    /// Send, and an arrow that opens Send Later. ⌘↵ sends.
    private var sendButton: some View {
        HStack(spacing: 0) {
            Button { hub.send(model, completion: onClose) } label: {
                HStack(spacing: 6) {
                    Text(model.schedule == nil ? "Send" : "Schedule").font(GNFont.control)
                    Text("⌘↵").font(GNFont.mono).opacity(0.6)
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .frame(height: GNSize.sendButton)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            Rectangle().fill(GNToken.onAcc.color.opacity(0.25)).frame(width: 1, height: 16)
            Button { laterOpen.toggle() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 9)
                    .frame(height: GNSize.sendButton)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send Later")
        }
        .foregroundStyle(GNToken.onAcc.color)
        .background(tint.color, in: Capsule())
        .opacity(model.canSend ? 1 : 0.5)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                label("From")
                fromMenu
                Spacer(minLength: 8)
                SignatureMenu(model: model)
                Button("Other address…") { otherOpen = true }
                    .buttonStyle(.plain)
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text2.color)
                    .popover(isPresented: $otherOpen, arrowEdge: .bottom) { OtherAddressPopover(model: model) { otherOpen = false } }
            }
            .frame(height: 38)
            row
            RecipientField(label: "To", addresses: $model.to, contacts: hub.contacts, tint: tint) {
                HStack(spacing: 10) {
                    if !model.showsCc { Button("Cc") { model.showsCc = true }.buttonStyle(.plain) }
                    if !model.showsBcc { Button("Bcc") { model.showsBcc = true }.buttonStyle(.plain) }
                }
                .font(GNFont.control)
                .foregroundStyle(GNToken.text3.color)
            }
            if model.showsCc { RecipientField(label: "Cc", addresses: $model.cc, contacts: hub.contacts, tint: tint) { EmptyView() } }
            if model.showsBcc { RecipientField(label: "Bcc", addresses: $model.bcc, contacts: hub.contacts, tint: tint) { EmptyView() } }
            row
            HStack(spacing: 8) {
                label("Subject")
                TextField("", text: $model.subject)
                    .textFieldStyle(.plain)
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                    .accessibilityLabel("Subject")
            }
            .frame(height: 36)
            row
        }
        .padding(.horizontal, 16)
        .zIndex(2)
    }

    private var row: some View { Divider().overlay(GNToken.border.color) }

    private func label(_ text: String) -> some View {
        Text(text).font(GNFont.control).foregroundStyle(GNToken.text3.color).frame(width: 52, alignment: .leading)
    }

    private var fromMenu: some View {
        Menu {
            ForEach(model.senders) { sender in
                Button { model.from = sender } label: {
                    let title = "\(sender.name) <\(sender.email)>"
                    if sender == model.from { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(tint.color).frame(width: 8, height: 8)
                Text(model.from.address.formatted).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(GNToken.text3.color)
            }
            .padding(.horizontal, 10)
            .frame(height: GNSize.popup)
            .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("From")
    }

    private var formatBar: some View {
        HStack {
            if session.showsFormatBar { ComposerFormatBar(session: session) }
            Spacer(minLength: 8)
            Button { session.openAIBar() } label: {
                Label("Draft with AI", systemImage: "sparkles").font(GNFont.control).foregroundStyle(GNToken.text.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(model.isAIBarOpen ? GNToken.bgHover.color : .clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(GNToken.border.color))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("j", modifiers: .command)
            .help("Draft with AI (⌘J)")
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }
}

/// Scene content of a composer window: finds the model the hub prepared for the id.
struct ComposerWindowHost: View {
    let hub: ComposerHub
    let id: ComposerWindowID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let model = hub.windows[id.id] {
            ComposerWindowView(model: model, session: hub.session(for: model), hub: hub) {
                hub.closeWindow(id.id)
            }
            .onChange(of: hub.windows[id.id] == nil) { _, gone in if gone { dismiss() } }
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }
}
