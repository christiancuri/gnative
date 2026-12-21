import Foundation
import GNCore
import GNDesign
import SwiftUI

/// Plain text to the HTML the store keeps, and back (for the list's one-line preview and the editor).
enum RichTextLite {
    static func html(fromPlain text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            let escaped = line.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return "<div>\(escaped.isEmpty ? "<br>" : escaped)</div>"
        }.joined()
    }

    static func plain(fromHTML html: String) -> String {
        var text = html.replacingOccurrences(of: "</div>", with: "\n").replacingOccurrences(of: "<br>", with: "")
            .replacingOccurrences(of: "<br/>", with: "\n").replacingOccurrences(of: "</p>", with: "\n")
        while let open = text.range(of: "<"), let close = text.range(of: ">", range: open.lowerBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound...close.lowerBound)
        }
        return text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct WritingPane: View {
    let model: SettingsModel
    @State private var signatures: [Signature] = []
    @State private var templates: [Template] = []
    @State private var selectedSignature: String?
    @State private var selectedTemplate: String?
    @State private var editingSignature: Signature?
    @State private var editingTemplate: Template?
    @State private var showBlocklist = false

    private var library: any SettingsLibrary { model.services.library }

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.xl) {
            SettingsGroup(title: "Composing") {
                GNSettingsCard {
                    PopupRow(title: "Compose From", selection: model.binding(\.general.composeFrom), label: \.settingsTitle)
                    PopupRow(title: "Undo Send Delay", selection: model.binding(\.writing.undoSend), label: \.settingsTitle)
                    PopupRow(title: "Format", selection: model.binding(\.writing.format), label: \.settingsTitle)
                    PopupRow(title: "Default Font", selection: model.binding(\.writing.defaultFont), label: \.settingsTitle)
                    PopupRow(title: "When Replying With Selected Text", selection: model.binding(\.writing.selectionQuoting), label: \.settingsTitle)
                    SwitchRow(title: "Show entire address of recipients", isOn: model.binding(\.writing.showEntireAddress))
                    GNSettingsRow("Address suggestions") {
                        Button("Manage Address Suggestions Blocklist…") { showBlocklist = true }.buttonStyle(GNSecondaryButtonStyle())
                    }
                }
            }
            SettingsColumns {
                SettingsGroup(title: "Templates") {
                    GNSettingsCard {
                        ForEach(templates) { template in
                            LibraryRow(
                                title: template.name,
                                detail: RichTextLite.plain(fromHTML: template.bodyHTML),
                                isSelected: selectedTemplate == template.id,
                                select: { selectedTemplate = template.id },
                                edit: { editingTemplate = template }
                            )
                        }
                        ListFooter(count: "\(templates.count) template\(templates.count == 1 ? "" : "s")", canRemove: selectedTemplate != nil) {
                            editingTemplate = Template(name: "", position: templates.count)
                        } onRemove: {
                            guard let id = selectedTemplate else { return }
                            Task { await library.deleteTemplate(id: id); selectedTemplate = nil; await reload() }
                        }
                    }
                }
            } trailing: {
                SettingsGroup(title: "gnative Signatures") {
                    GNSettingsCard {
                        ForEach(signatures) { signature in
                            LibraryRow(
                                title: signature.name,
                                detail: RichTextLite.plain(fromHTML: signature.bodyHTML),
                                isSelected: selectedSignature == signature.id,
                                select: { selectedSignature = signature.id },
                                edit: { editingSignature = signature },
                                dot: dot(for: signature)
                            )
                        }
                        ListFooter(count: "\(signatures.count) signature\(signatures.count == 1 ? "" : "s")", canRemove: selectedSignature != nil) {
                            editingSignature = Signature(name: "", position: signatures.count)
                        } onRemove: {
                            guard let id = selectedSignature else { return }
                            Task { await library.deleteSignature(id: id); selectedSignature = nil; await reload() }
                        }
                        SwitchRow(title: "Insert before quoted text and omit the “--” line preceding it",
                            isOn: model.binding(\.writing.insertSignatureBeforeQuotedText))
                    }
                }
            }
        }
        .task { await reload() }
        .sheet(item: $editingTemplate) { template in
            LibraryEditor(kind: "Template", name: template.name, subject: template.subject, body: RichTextLite.plain(fromHTML: template.bodyHTML),
                showsSubject: true) { name, subject, body in
                var saved = template
                saved.name = name
                saved.subject = subject
                saved.bodyHTML = RichTextLite.html(fromPlain: body)
                Task { await library.save(saved); await reload() }
            }
        }
        .sheet(item: $editingSignature) { signature in
            LibraryEditor(kind: "Signature", name: signature.name, subject: nil, body: RichTextLite.plain(fromHTML: signature.bodyHTML),
                showsSubject: false) { name, _, body in
                var saved = signature
                saved.name = name
                saved.bodyHTML = RichTextLite.html(fromPlain: body)
                Task { await library.save(saved); await reload() }
            }
        }
        .sheet(isPresented: $showBlocklist) {
            BlocklistEditor(entries: model.binding(\.writing.addressSuggestionBlocklist)) { showBlocklist = false }
        }
    }

    /// The account colour dot of a signature that an account uses for new messages.
    private func dot(for signature: Signature) -> AccountTint? {
        model.accounts.first { model.preferences.account($0.id).newMessageSignatureID == signature.id }.map { model.tint(for: $0.id) }
    }

    private func reload() async {
        signatures = await library.signatures()
        templates = await library.templates()
    }
}

private struct LibraryRow: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let select: () -> Void
    let edit: () -> Void
    var dot: AccountTint?

    var body: some View {
        HStack(spacing: GNSpacing.m) {
            if let dot { Circle().fill(dot.color).frame(width: 10, height: 10).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Untitled" : title).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Text(detail.components(separatedBy: "\n").first ?? "").font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, GNSpacing.l)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? GNToken.bgHover.color : .clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: edit)
        .onTapGesture(perform: select)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Edit", edit)
    }
}

/// Name (and subject) and text of a template or signature.
private struct LibraryEditor: View {
    let kind: String
    @State var name: String
    @State var subject: String
    @State var text: String
    let showsSubject: Bool
    let save: (String, String?, String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(kind: String, name: String, subject: String?, body: String, showsSubject: Bool, save: @escaping (String, String?, String) -> Void) {
        self.kind = kind
        _name = State(initialValue: name)
        _subject = State(initialValue: subject ?? "")
        _text = State(initialValue: body)
        self.showsSubject = showsSubject
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(name.isEmpty ? "New \(kind)" : "Edit \(kind)").font(GNFont.title).foregroundStyle(GNToken.text.color)
            SettingsTextField(placeholder: "Name", text: $name)
            if showsSubject { SettingsTextField(placeholder: "Subject", text: $subject) }
            TextEditor(text: $text)
                .font(GNFont.control)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 180)
                .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                .accessibilityLabel("Text")
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(name.trimmingCharacters(in: .whitespaces), showsSubject && !subject.isEmpty ? subject : nil, text)
                    dismiss()
                }
                .buttonStyle(GNPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(GNToken.bgRaised.color)
    }
}

/// The addresses that never show up in address suggestions.
private struct BlocklistEditor: View {
    @Binding var entries: [String]
    let done: () -> Void
    @State private var newEntry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Address Suggestions Blocklist").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text("These addresses never appear as suggestions when you write a message.").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(entries, id: \.self) { entry in
                        HStack {
                            Text(entry).font(GNFont.control).foregroundStyle(GNToken.text.color)
                            Spacer()
                            GNIconButton("minus.circle", label: "Remove \(entry)") { entries.removeAll { $0 == entry } }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                    }
                    if entries.isEmpty { Text("No blocked addresses").font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(16) }
                }
            }
            .frame(height: 150)
            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
            HStack {
                SettingsTextField(placeholder: "name@example.com", text: $newEntry)
                Button("Add") {
                    let address = newEntry.trimmingCharacters(in: .whitespaces).lowercased()
                    if address.contains("@"), !entries.contains(address) { entries.append(address) }
                    newEntry = ""
                }
                .buttonStyle(GNSecondaryButtonStyle())
            }
            HStack { Spacer(); Button("Done", action: done).buttonStyle(GNPrimaryButtonStyle()).keyboardShortcut(.defaultAction) }
        }
        .padding(20)
        .frame(width: 420)
        .background(GNToken.bgRaised.color)
    }
}
