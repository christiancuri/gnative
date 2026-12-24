import GNCore
import GNDesign
import SwiftUI

/// New View and Edit View (SW-81): a name and a checklist of the accounts. Create / Save stays off until there is a name and at least
/// two accounts. Esc cancels; Return confirms when the form is valid.
struct ViewSheetView: View {
    let model: MainWindowModel
    let sheet: MainWindowModel.ViewSheet
    /// Captures and previews: a filled-in form (the real sheet starts empty on New View).
    var preset: (name: String, chosen: Set<AccountID>)?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var chosen: Set<AccountID> = []
    @State private var error: String?
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                TextField("Work, Family…", text: $name)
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
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Accounts (at least 2)").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                VStack(spacing: 2) {
                    ForEach(model.accounts) { account in accountRow(account) }
                }
            }
            if let error { Text(error).font(GNFont.hint).foregroundStyle(GNToken.danger.color) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button { submit() } label: { Text(primaryTitle) }
                    .buttonStyle(GNPrimaryButtonStyle())
                    .disabled(!isValid || working)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(GNToken.bgRaised.color)
        .onAppear { prepare() }
    }

    private var editing: AccountViewID? {
        if case let .edit(id) = sheet { id } else { nil }
    }

    private var title: String { editing == nil ? "New View" : "Edit View" }
    private var primaryTitle: String { editing == nil ? "Create" : "Save" }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && chosen.count >= AccountView.minMembers
    }

    private func accountRow(_ account: RailAccount) -> some View {
        let isOn = chosen.contains(account.id)
        return Button {
            if isOn { chosen.remove(account.id) } else { chosen.insert(account.id) }
            error = nil
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(model.tintFor(account.id).color)
                    .frame(width: 24, height: 24)
                    .overlay(Text(account.initial).font(.system(size: 12, weight: .bold)).foregroundStyle(GNToken.onAcc.color))
                VStack(alignment: .leading, spacing: 0) {
                    Text(account.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                    Text(account.email).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                }
                Spacer(minLength: 8)
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16))
                    .foregroundStyle(isOn ? GNToken.text.color : GNToken.text3.color)
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
            .background(isOn ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(account.name), \(account.email)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func prepare() {
        if let preset {
            name = preset.name
            chosen = preset.chosen
        } else if let editing, let view = model.view(editing) {
            name = view.name
            chosen = Set(view.accountIDs)
        }
        focused = true
    }

    private func submit() {
        guard isValid, !working else { return }
        working = true
        let members = model.accounts.map(\.id).filter(chosen.contains)
        Task {
            defer { working = false }
            do {
                if let editing {
                    try await model.updateView(editing, name: name, accountIDs: members)
                } else {
                    try await model.createView(name: name, accountIDs: members)
                }
                dismiss()
            } catch let failure as AccountViewError {
                error = Self.message(failure)
            } catch {
                self.error = "Couldn’t save the view."
            }
        }
    }

    private static func message(_ error: AccountViewError) -> String {
        switch error {
        case .emptyName: "Give the view a name."
        case .nameTooLong: "The name can have at most \(AccountView.maxNameLength) characters."
        case .tooFewAccounts: "Pick at least two accounts."
        case .duplicateAccounts, .unknownAccount, .invalidOrder: "Couldn’t save the view."
        case .unknownView: "This view no longer exists."
        }
    }
}

#if DEBUG
#Preview("New View · dark") { ViewSheetPreview().preferredColorScheme(.dark) }
#Preview("New View · light") { ViewSheetPreview().preferredColorScheme(.light) }

private struct ViewSheetPreview: View {
    @State private var model: MainWindowModel?

    var body: some View {
        Group {
            if let model {
                ViewSheetView(model: model, sheet: .create, preset: ("Work", [FixtureDataSource.personal, FixtureDataSource.nodo]))
            } else {
                Color.clear
            }
        }
        .task {
            let made = MainWindowModel.fixture()
            await made.loadAll()
            model = made
        }
    }
}
#endif
