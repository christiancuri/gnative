import GNAppCore
import GNCore
import GNDesign
import SwiftUI

/// New Label, Rename Label and Delete Label (HANDOFF-2 overlays). The name is checked as the user types the next character; Gmail's own
/// refusal (offline, quota) shows under the field and the sheet stays open.
struct LabelSheetView: View {
    let model: MainWindowModel
    let sheet: MainWindowModel.LabelSheet
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var account: AccountID?
    @State private var parent: String?
    @State private var error: String?
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
            switch sheet {
            case let .delete(label): confirmation(label)
            default: form
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(GNToken.bgRaised.color)
        .onAppear { prepare() }
    }

    private var title: String {
        switch sheet {
        case .create: "New Label"
        case .rename: "Rename Label"
        case .delete: "Delete Label"
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Please enter a new label name:").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                TextField("Label name", text: $name)
                    .textFieldStyle(.plain)
                    .font(GNFont.body)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous)
                            .strokeBorder(error == nil ? GNToken.border.color : GNToken.danger.color)
                    )
                    .focused($focused)
                    .onSubmit { submit() }
                    .onChange(of: name) { error = nil }
                if let error { Text(error).font(GNFont.hint).foregroundStyle(GNToken.danger.color) }
            }
            if case .create = sheet {
                if model.accounts.count > 1 {
                    Picker("Account", selection: $account) {
                        ForEach(model.accounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                Picker("Nest label under", selection: $parent) {
                    Text("None").tag(String?.none)
                    ForEach(parentChoices, id: \.self) { Text($0).tag(Optional($0)) }
                }
            }
            buttons(primary: sheetIsRename ? "Rename" : "Create")
        }
    }

    private var sheetIsRename: Bool {
        if case .rename = sheet { true } else { false }
    }

    private var parentChoices: [String] {
        guard let account else { return [] }
        return (model.labels[account] ?? []).filter { $0.depth == 0 }.map(\.name).sorted()
    }

    private func confirmation(_ label: SidebarLabel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Delete “\(label.name)”? The conversations stay in your account; they only lose this label. This can’t be undone.")
                .font(GNFont.body).foregroundStyle(GNToken.text2.color).fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).font(GNFont.hint).foregroundStyle(GNToken.danger.color) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button { submit() } label: { Text(working ? "Deleting…" : "Delete") }
                    .buttonStyle(GNPrimaryButtonStyle()).disabled(working).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func buttons(primary: String) -> some View {
        HStack {
            Spacer()
            Button("Cancel") { dismiss() }.buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
            Button { submit() } label: { Text(working ? "Working…" : primary) }
                .buttonStyle(GNPrimaryButtonStyle())
                .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Actions

    private func prepare() {
        switch sheet {
        case let .create(chosen, nested):
            account = chosen ?? model.accounts.first?.id
            parent = nested
        case let .rename(label):
            account = label.accountID
            name = label.name.split(separator: "/").last.map(String.init) ?? label.name
        case let .delete(label):
            account = label.accountID
        }
        focused = true
    }

    private func submit() {
        guard !working, let account else { return }
        // The same rules as the services, so the message shows before any request.
        if case .delete = sheet {} else {
            do {
                var existing = model.labelNames(of: account)
                var ignoring: String?
                if case let .rename(label) = sheet { ignoring = label.name }
                if let ignoring { existing.removeAll { $0 == ignoring } }
                _ = try LabelNameRules.validate(name, existing: existing)
            } catch {
                self.error = error.message
                return
            }
        }
        guard let services = model.services else {
            dismiss()
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                switch sheet {
                case .create: try await services.createLabel(name: name, parent: parent, account: account)
                case let .rename(label): try await services.renameLabel(id: label.id, to: name, account: account)
                case let .delete(label): try await services.deleteLabel(id: label.id, account: account)
                }
                await model.loadAll()
                dismiss()
            } catch let failure as LabelNameError {
                error = failure.message
            } catch {
                self.error = "Couldn’t reach Gmail. Check your connection and try again."
            }
        }
    }
}

extension MainWindowModel {
    /// The label sheet on screen (New Label, Rename, Delete).
    enum LabelSheet: Identifiable, Equatable {
        case create(account: AccountID?, parent: String?)
        case rename(SidebarLabel)
        case delete(SidebarLabel)

        var id: String {
            switch self {
            case let .create(account, parent): "create/\(account?.rawValue ?? "")/\(parent ?? "")"
            case let .rename(label): "rename/\(label.accountID.rawValue)/\(label.id)"
            case let .delete(label): "delete/\(label.accountID.rawValue)/\(label.id)"
            }
        }
    }

    /// The full names of an account's labels, for the "Nest under" menu and the duplicate check of the sheet.
    func labelNames(of account: AccountID) -> [String] { (labels[account] ?? []).map(\.name) }

    func newLabel() {
        var account: AccountID? = selection.scope.accountID
        if account == nil { account = accounts.first?.id }
        labelSheet = .create(account: account, parent: nil)
    }

    /// The conversation the menus act on: the one open in the reader, else the focused row.
    var focusedKey: ThreadKey? { activeConversation?.content?.key ?? selection.focused }
}
