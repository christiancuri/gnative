import GNCore
import GNDesign
import SwiftUI

/// The account's Gmail filters: the list on the left, the editor on the right (no sheet). Filters live in Gmail and run on Google's side.
struct FiltersPage: View {
    let model: SettingsModel
    let account: RailAccount
    @State private var filters: [FilterItem] = []
    @State private var labels: [LabelItem] = []
    @State private var selection: String?
    @State private var draft: FilterDraft?
    @State private var isNew = false
    @State private var error: String?
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var loaded = false

    private var admin: any AccountAdmin { model.services.accounts }
    private var tint: AccountTint { model.tint(for: account.id) }

    var body: some View {
        HStack(alignment: .top, spacing: GNSpacing.xl) {
            list.frame(width: 300)
            Group {
                if let draft { editor(draft) } else { placeholder }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .task { await load() }
        .onChange(of: FilterPrefill.shared.revision) { Task { await load() } }
        .confirmationDialog("Delete this filter?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Filter", role: .destructive) { deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Gmail stops applying it to new mail. Mail that is already filed stays where it is.")
        }
    }

    // MARK: List

    private var list: some View {
        SettingsGroup(title: "Filters in \(account.name)", footnote: "Filters live in Gmail and run on Google’s side; gnative edits them for this account.") {
            GNSettingsCard {
                ForEach(filters) { filter in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(filter.draft.queryLine).font(.system(size: 13, weight: .medium,
                            design: .monospaced)).foregroundStyle(GNToken.text.color).lineLimit(1)
                        Text(filter.draft.actionsLine).font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1)
                    }
                    .padding(.horizontal, GNSpacing.l)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selection == filter.id ? GNToken.bgHover.color : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture { select(filter) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(selection == filter.id ? [.isButton, .isSelected] : .isButton)
                }
                if filters.isEmpty && loaded {
                    Text("No filters yet").font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(GNSpacing.l)
                }
                ListFooter(count: "\(filters.count) filter\(filters.count == 1 ? "" : "s")", canRemove: selection != nil) {
                    startNew()
                } onRemove: { confirmDelete = true }
            }
        }
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 22)).foregroundStyle(GNToken.text3.color)
            Text("Select a filter, or add one with +").font(GNFont.control).foregroundStyle(GNToken.text3.color)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    // MARK: Editor

    private func binding<Value>(_ keyPath: WritableKeyPath<FilterDraft, Value>) -> Binding<Value> {
        Binding(get: { draft?[keyPath: keyPath] ?? FilterDraft()[keyPath: keyPath] }, set: { draft?[keyPath: keyPath] = $0 })
    }

    private func editor(_ current: FilterDraft) -> some View {
        VStack(alignment: .leading, spacing: GNSpacing.l) {
            SettingsGroup(title: isNew ? "New Filter" : "Edit Filter") {
                HStack(spacing: 10) {
                    Circle().fill(tint.color).frame(width: 10, height: 10).accessibilityHidden(true)
                    Text(current.summary).font(GNFont.control).foregroundStyle(GNToken.text.color).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(GNSpacing.m)
                .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
                .accessibilityLabel("Summary: \(current.summary)")
            }
            SettingsGroup(title: "If the message matches all of these") {
                GNSettingsCard {
                    SettingsFieldRow(title: "From:", text: binding(\.from), fieldWidth: 300)
                    SettingsFieldRow(title: "To:", text: binding(\.to), fieldWidth: 300)
                    SettingsFieldRow(title: "Subject:", text: binding(\.subject), fieldWidth: 300)
                    SettingsFieldRow(title: "Has the words:", text: binding(\.hasWords), fieldWidth: 300)
                    SettingsFieldRow(title: "Doesn’t have:", text: binding(\.doesntHave), fieldWidth: 300)
                    SwitchRow(title: "Has attachment", isOn: binding(\.hasAttachment), tint: tint)
                }
            }
            SettingsGroup(title: "Perform these actions") {
                GNSettingsCard {
                    SwitchRow(title: "Skip the Inbox (Archive it)", isOn: binding(\.skipInbox), tint: tint)
                    SwitchRow(title: "Mark as read", isOn: binding(\.markRead), tint: tint)
                    SwitchRow(title: "Star it", isOn: binding(\.star), tint: tint)
                    labelRow
                    forwardRow
                    SwitchRow(title: "Move to Trash", isOn: binding(\.moveToTrash), tint: tint)
                }
            }
            HStack(spacing: 8) {
                if let message = error ?? current.problem {
                    Text(message).font(GNFont.hint).foregroundStyle(error == nil ? GNToken.text3.color : GNToken.danger.color)
                }
                Spacer()
                Button("Cancel") { cancel() }.buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.buttonStyle(GNPrimaryButtonStyle()).disabled(!current.isValid || saving).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var labelRow: some View {
        GNSettingsRow("Apply label:") {
            HStack(spacing: 8) {
                GNPopup(
                    selection: Binding(
                        get: { draft?.labelID },
                        set: { id in
                            draft?.labelID = id
                            draft?.labelName = labels.first { $0.id == id }?.name
                            if id != nil { draft?.applyLabel = true }
                        }
                    ),
                    options: [.init("Choose…", value: nil)] + labels.map { .init($0.name, value: Optional($0.id)) }
                )
                Color.clear.frame(width: 0, height: 0).settingsSwitch(binding(\.applyLabel), tint: tint, label: "Apply label")
            }
        }
    }

    private var forwardRow: some View {
        GNSettingsRow("Forward to:") {
            HStack(spacing: 8) {
                SettingsTextField(placeholder: "Forward to", text: binding(\.forwardTo), width: 220)
                Color.clear.frame(width: 0, height: 0).settingsSwitch(binding(\.forwardEnabled), tint: tint, label: "Forward")
            }
        }
    }

    // MARK: Actions

    private func load() async {
        filters = (try? await admin.filters(for: account.id)) ?? []
        labels = (try? await admin.labels(for: account.id)) ?? []
        model.filterCounts[account.id] = filters.count
        loaded = true
        if let prefilled = FilterPrefill.shared.take(for: account.id) {
            startNew()
            draft = prefilled
        } else if draft == nil, let first = filters.first {
            select(first)
        }
    }

    private func select(_ filter: FilterItem) {
        selection = filter.id
        draft = filter.draft
        isNew = false
        error = nil
    }

    private func startNew() {
        selection = nil
        draft = FilterDraft()
        isNew = true
        error = nil
    }

    private func cancel() {
        error = nil
        if let selected = filters.first(where: { $0.id == selection }) { select(selected) } else {
            draft = nil
            isNew = false
        }
    }

    private func save() {
        guard let current = draft, current.isValid else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let saved = try await admin.saveFilter(current, replacing: isNew ? nil : selection, for: account.id)
                await load()
                if let item = filters.first(where: { $0.id == saved.id }) { select(item) }
            } catch {
                self.error = "Gmail could not save the filter. Try again."
            }
        }
    }

    private func deleteSelected() {
        guard let id = selection else { return }
        Task {
            do {
                try await admin.deleteFilter(id: id, for: account.id)
                selection = nil
                draft = nil
                await load()
            } catch {
                self.error = "Gmail could not delete the filter."
            }
        }
    }
}
