import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Hosts the controller's web view.
struct ComposerEditorView: NSViewRepresentable {
    let controller: ComposerEditorController

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        controller.webView.removeFromSuperview()
        controller.webView.frame = container.bounds
        controller.webView.autoresizingMask = [.width, .height]
        container.addSubview(controller.webView)
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {
        if controller.webView.superview !== view {
            controller.webView.removeFromSuperview()
            controller.webView.frame = view.bounds
            controller.webView.autoresizingMask = [.width, .height]
            view.addSubview(controller.webView)
        }
    }
}

/// Wraps its children into lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? 400, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.maxX, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for (index, frame) in rows.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat, maxX: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            size.width = min(size.width, width)
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (frames, y + lineHeight, maxX)
    }
}

/// One address in a recipient field: avatar, name and address; red outline when the address is not valid.
struct AddressToken: View {
    let address: EmailAddress
    let tint: AccountTint
    let remove: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(address.initials.isEmpty ? "@" : address.initials)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GNToken.onAcc.color)
                .frame(width: 18, height: 18)
                .background(tint.color, in: Circle())
            Text(address.displayName).font(GNFont.control).foregroundStyle(GNToken.text.color)
            if address.name?.isEmpty == false {
                Text(address.email).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(GNToken.text3.color)
            }
            .buttonStyle(.plain)
            .opacity(isHovering ? 1 : 0.5)
            .accessibilityLabel("Remove \(address.displayName)")
        }
        .lineLimit(1)
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .frame(height: 26)
        .background(GNToken.bgHover.color, in: Capsule())
        .overlay(Capsule().strokeBorder(address.isValid ? Color.clear : GNToken.danger.color, lineWidth: 1))
        .onHover { isHovering = $0 }
    }
}

/// To, Cc or Bcc: tokens and a field, with address suggestions below while typing.
struct RecipientField<Trailing: View>: View {
    let label: String
    @Binding var addresses: [EmailAddress]
    let contacts: any ContactSuggesting
    let tint: AccountTint
    @ViewBuilder var trailing: Trailing
    @State private var text = ""
    @State private var suggestions: [ContactSuggestion] = []
    @State private var highlight = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(GNFont.control)
                .foregroundStyle(GNToken.text3.color)
                .frame(width: 52, alignment: .leading)
                .frame(minHeight: 26)
            FlowLayout(spacing: 6, lineSpacing: 4) {
                ForEach(addresses, id: \.id) { address in
                    AddressToken(address: address, tint: tint) { addresses.removeAll { $0.id == address.id } }
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                    .frame(minWidth: 40, idealWidth: 120, minHeight: 26)
                    .focused($focused)
                    .onSubmit { commit() }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.tab) { text.isEmpty ? .ignored : (commit(), .handled).1 }
                    .onKeyPress(.delete) {
                        guard text.isEmpty, !addresses.isEmpty else { return .ignored }
                        addresses.removeLast()
                        return .handled
                    }
                    .accessibilityLabel(label)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing.frame(minHeight: 26)
        }
        .padding(.vertical, 3)
        .overlay(alignment: .topLeading) { if focused, !suggestions.isEmpty { suggestionList.offset(x: 60, y: 34) } }
        .zIndex(focused && !suggestions.isEmpty ? 10 : 0)
        .onChange(of: text) { _, value in textChanged(value) }
        .onChange(of: focused) { _, value in if !value { commit(); suggestions = [] } }
        .task(id: text) {
            let query = text
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            suggestions = await contacts.suggestions(matching: query, limit: 5).filter { suggestion in
                !addresses.contains { $0.email.lowercased() == suggestion.email.lowercased() }
            }
            highlight = 0
        }
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element.email) { index, suggestion in
                Button { add(suggestion) } label: {
                    HStack(spacing: 8) {
                        Text(suggestion.name ?? suggestion.email).font(GNFont.control).foregroundStyle(GNToken.text.color)
                        if suggestion.name != nil { Text(suggestion.email).font(GNFont.hint).foregroundStyle(GNToken.text3.color) }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: GNSize.menuItem)
                    .background(index == highlight ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: GNRadius.menuItem, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 340)
        .gnOverlaySurface()
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !suggestions.isEmpty else { return .ignored }
        highlight = (highlight + step + suggestions.count) % suggestions.count
        return .handled
    }

    private func add(_ suggestion: ContactSuggestion) {
        let address = EmailAddress(name: suggestion.name, email: suggestion.email)
        if !addresses.contains(where: { $0.id == address.id }) { addresses.append(address) }
        text = ""
        suggestions = []
    }

    private func textChanged(_ value: String) {
        let separated = value.contains(",") || value.contains(";") || value.contains("\n")
        let finished = value.last == " " && EmailAddress.isValid(value.trimmingCharacters(in: .whitespaces))
        if separated || finished { commit() }
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !suggestions.isEmpty, suggestions.indices.contains(highlight), !trimmed.isEmpty, !trimmed.contains("@") || trimmed.count < 3 {
            add(suggestions[highlight])
            return
        }
        guard !trimmed.isEmpty else { text = ""; return }
        let parsed = EmailAddress.parseList(trimmed)
        let added = parsed.isEmpty ? [EmailAddress(email: trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ",; ")))] : parsed
        for address in added where !addresses.contains(where: { $0.id == address.id }) { addresses.append(address) }
        text = ""
        suggestions = []
    }
}

/// Dashed line from the account avatar at the top to the send node at the bottom (HANDOFF §3.4).
struct ComposerGutter: View {
    let tint: AccountTint
    let initials: String
    static let width: CGFloat = 64

    var body: some View {
        VStack(spacing: 0) {
            SenderAvatar(.draft, tint: tint, initials: initials)
                .scaleEffect(32 / SenderAvatar.size)
                .frame(width: 32, height: 32)
                .conversationLineCutout()
            ConversationLine(tint: tint, style: .dashed).frame(maxHeight: .infinity)
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint.color)
                .frame(width: 32, height: 32)
                .overlay(Circle().strokeBorder(tint.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                .conversationLineCutout()
        }
        .frame(width: Self.width)
        .accessibilityHidden(true)
    }
}

/// B I U S, lists, link and clear style; the buttons light up with the formatting under the cursor.
struct ComposerFormatBar: View {
    let session: ComposerSession
    var compact = false
    @State private var linkOpen = false
    @State private var linkText = ""

    var body: some View {
        HStack(spacing: 2) {
            GNIconButton("bold", label: "Bold", isActive: session.format.bold) { session.controller.exec(.bold) }
                .keyboardShortcut("b", modifiers: .command)
            GNIconButton("italic", label: "Italic", isActive: session.format.italic) { session.controller.exec(.italic) }
                .keyboardShortcut("i", modifiers: .command)
            if !compact {
                GNIconButton("underline", label: "Underline", isActive: session.format.underline) { session.controller.exec(.underline) }
                    .keyboardShortcut("u", modifiers: .command)
                GNIconButton("strikethrough", label: "Strikethrough", isActive: session.format.strike) { session.controller.exec(.strike) }
            }
            divider
            GNIconButton("list.bullet", label: "Bulleted List", isActive: session.format.unorderedList) { session.controller.exec(.ul) }
            GNIconButton("list.number", label: "Numbered List", isActive: session.format.orderedList) { session.controller.exec(.ol) }
            if !compact {
                divider
                GNIconButton("link", label: "Link", isActive: session.format.link != nil) {
                    linkText = session.format.link ?? "https://"
                    linkOpen = true
                }
                .keyboardShortcut("k", modifiers: .command)
                .popover(isPresented: $linkOpen, arrowEdge: .bottom) { linkPopover }
                GNIconButton("eraser", label: "Clear Formatting") { session.controller.exec(.removeFormat) }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(GNToken.border.color).frame(width: 1, height: 16).padding(.horizontal, 4)
    }

    private var linkPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Link").font(GNFont.control).foregroundStyle(GNToken.text2.color)
            TextField("https://", text: $linkText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit { applyLink() }
            HStack {
                if session.format.link != nil {
                    Button("Remove") { session.controller.exec(.link, argument: ""); linkOpen = false }.buttonStyle(GNSecondaryButtonStyle())
                }
                Spacer()
                Button("Add Link") { applyLink() }.buttonStyle(GNPrimaryButtonStyle())
            }
        }
        .padding(14)
    }

    private func applyLink() {
        session.controller.exec(.link, argument: linkText)
        linkOpen = false
    }
}

/// "Draft with AI" bar: What should the email say? Draft, ×. The border and glow use the sender account colour.
struct ComposerAIBar: View {
    @Bindable var model: ComposerModel
    let session: ComposerSession
    let tint: AccountTint
    @FocusState private var focused: Bool
    @Environment(\.composerHub) private var hub

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 14)).foregroundStyle(tint.color)
            if session.aiNotConfigured {
                Text("AI isn’t set up yet.").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                Spacer(minLength: 8)
                Button("Set up AI…") { hub?.openSettings() }.buttonStyle(GNPillButtonStyle(tint: tint))
            } else if model.isAIWriting {
                ProgressView().controlSize(.small)
                Text("Writing…").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                Spacer(minLength: 8)
                Button { session.stopAI() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 11)).foregroundStyle(GNToken.onAcc.color)
                        .frame(width: 26, height: 26).background(tint.color, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            } else {
                TextField("What should the email say?", text: $model.aiPrompt)
                    .textFieldStyle(.plain)
                    .font(GNFont.body)
                    .foregroundStyle(GNToken.text.color)
                    .focused($focused)
                    .onSubmit { session.draftWithAI(prompt: model.aiPrompt) }
                Button("Draft") { session.draftWithAI(prompt: model.aiPrompt) }
                    .buttonStyle(GNPillButtonStyle(tint: tint))
                    .disabled(model.aiPrompt.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Button { session.stopAI(); session.dismissAIMessage(); model.isAIBarOpen = false } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(GNToken.text3.color).frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(tint.color, lineWidth: 1.5))
        .shadow(color: tint.color.opacity(0.28), radius: 10)
        .onAppear { focused = true }
    }
}

/// Attachment chips with their size and ×.
struct ComposerAttachmentChips: View {
    let model: ComposerModel
    let session: ComposerSession

    var body: some View {
        if !model.attachments.isEmpty {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                ForEach(model.attachments) { attachment in
                    HStack(spacing: 8) {
                        Image(systemName: attachment.isImage ? "photo" : "doc").font(.system(size: 12)).foregroundStyle(GNToken.text2.color)
                        Text(attachment.filename).font(GNFont.control).foregroundStyle(GNToken.text.color).lineLimit(1)
                        Text(attachment.sizeText).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                        Button { session.remove(attachment) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(GNToken.text3.color)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(attachment.filename)")
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
                }
            }
        }
    }
}

/// The signature picker (account signatures, or none).
struct SignatureMenu: View {
    @Bindable var model: ComposerModel
    var showsLabel = true

    var body: some View {
        Menu {
            Button { model.chooseSignature(nil) } label: { check("None", on: model.selectedSignatureID == nil) }
            ForEach(model.availableSignatures) { signature in
                Button { model.chooseSignature(signature.id) } label: { check(signature.name, on: model.selectedSignatureID == signature.id) }
            }
        } label: {
            HStack(spacing: 6) {
                if showsLabel { Text("Signature").foregroundStyle(GNToken.text3.color) }
                Text(model.selectedSignature?.name ?? "None").foregroundStyle(GNToken.text.color)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(GNToken.text3.color)
            }
            .font(GNFont.control)
            .padding(.horizontal, 10)
            .frame(height: GNSize.popup)
            .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Signature")
    }

    @ViewBuilder
    private func check(_ title: String, on: Bool) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}
