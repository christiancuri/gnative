import GNCore
import GNDesign
import SwiftUI

/// The Settings window: account bar (76), menu (212) and content. The bar defines the scope: "all accounts" shows the app panels,
/// an account shows its page and its Filters.
struct SettingsView: View {
    let model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            SettingsRail(model: model)
            SettingsMenu(model: model)
            SettingsContent(model: model)
        }
        .frame(minWidth: 940, minHeight: 640)
        .background(GNToken.bgSurface.color)
        .ignoresSafeArea()
    }
}

/// The account bar of Settings: all accounts, each account, "+".
struct SettingsRail: View {
    let model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 44)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    if model.accounts.count > 1 {
                        AccountSpool(.all(model.accounts.prefix(3).map { model.tint(for: $0.id) }), isActive: model.scope == .all)
                            .contentShape(Rectangle())
                            .onTapGesture { model.select(.all) }
                            .help("All accounts")
                            .accessibilityLabel("All accounts")
                            .accessibilityAddTraits(.isButton)
                        Rectangle().fill(GNToken.border.color).frame(width: 40, height: 1)
                    }
                    ForEach(model.accounts) { account in
                        AccountSpool(
                            .account(model.tint(for: account.id), initial: account.initial),
                            status: account.connection == .signInExpired ? .signInExpired : .normal,
                            isActive: model.scope == .account(account.id)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { model.select(.account(account.id)) }
                        .help(account.name)
                        .accessibilityLabel(account.name)
                        .accessibilityAddTraits(.isButton)
                    }
                    AccountSpool(.add)
                        .contentShape(Rectangle())
                        .onTapGesture { model.onAddAccount() }
                        .help("Add Account")
                        .accessibilityLabel("Add Account")
                        .accessibilityAddTraits(.isButton)
                }
                .padding(.vertical, 12)
            }
        }
        .frame(width: GNSize.rail)
        .frame(maxHeight: .infinity)
        .background(GNToken.bgRail.color)
    }
}

/// The 212 pt menu: the panels, or the pages of the account; version at the bottom.
struct SettingsMenu: View {
    let model: SettingsModel
    @State private var confirmRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 16).padding(.top, 10).frame(height: 66, alignment: .top)
            VStack(spacing: 2) {
                switch model.scope {
                // Settings has no page of its own for a view: it never selects one, and shows the app panels if it did.
                case .all, .view: appItems
                case .account: accountItems
                }
            }
            .padding(.horizontal, 8)
            Spacer(minLength: 0)
            if case .account = model.scope { removeButton }
            footer
        }
        .frame(width: 212)
        .frame(maxHeight: .infinity)
        .background(GNToken.bgSide.color)
        .overlay(alignment: .trailing) { Rectangle().fill(GNToken.border.color).frame(width: 1) }
        .sheet(isPresented: $confirmRemoval) {
            if let account = model.selectedAccount {
                RemoveAccountAlert(account: account, tint: model.tint(for: account.id)) { revokeAccess in
                    confirmRemoval = false
                    Task { try? await model.removeSelectedAccount(revokeAccess: revokeAccess) }
                } cancel: { confirmRemoval = false }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.selectedAccount?.name ?? "Settings").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text(model.selectedAccount?.email ?? "All accounts").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
        }
    }

    @ViewBuilder private var appItems: some View {
        let panes = model.visiblePanes
        ForEach(panes) { pane in
            if pane == .ai || pane == .advanced { Color.clear.frame(height: 14) }
            MenuRow(title: pane.title, symbol: pane.symbol, isSelected: model.appPane == pane) { model.appPane = pane }
        }
        if panes.isEmpty {
            Text("No matching settings").font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(.top, 12)
        }
    }

    @ViewBuilder private var accountItems: some View {
        ForEach(AccountPage.allCases) { page in
            MenuRow(
                title: page.title,
                symbol: page.symbol,
                isSelected: model.accountPage == page,
                count: page == .filters ? model.selectedAccount.flatMap { model.filterCounts[$0.id] } : nil
            ) { model.accountPage = page }
        }
    }

    private var removeButton: some View {
        Button { confirmRemoval = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.portrait.and.arrow.right").frame(width: 20)
                Text("Remove Account…")
                Spacer()
            }
            .font(GNFont.control)
            .foregroundStyle(GNToken.danger.color)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(GNToken.border.color).frame(height: 1)
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("gnative \(Self.version)").font(GNFont.control).foregroundStyle(GNToken.text.color)
                    Text("Free. No subscription or license.").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    static var version: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0" }
}

private struct MenuRow: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    var count: Int?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 20)
                Text(title).font(GNFont.control)
                Spacer(minLength: 0)
                if let count { Text("\(count)").font(GNFont.hint).foregroundStyle(GNToken.text3.color) }
            }
            .foregroundStyle(isSelected ? GNToken.text.color : GNToken.text2.color)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                isSelected ? GNToken.bgHover.color : (hovering ? GNToken.bgHover.color.opacity(0.5) : .clear),
                in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Header and body of the open panel or page.
struct SettingsContent: View {
    let model: SettingsModel

    private var title: String {
        switch model.scope {
        case .all, .view: model.appPane.title
        case .account: model.accountPage.title
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
                Spacer()
                SearchField(text: Binding(get: { model.search }, set: { model.search = $0 }))
            }
            .padding(.horizontal, 32)
            .frame(height: 64)
            ScrollView {
                pane
                    .padding(.horizontal, 32)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GNToken.bgSurface.color)
    }

    @ViewBuilder private var pane: some View {
        switch model.scope {
        case .all, .view:
            switch model.appPane {
            case .general: GeneralPane(model: model)
            case .appearance: AppearancePane(model: model)
            case .list: ListPane(model: model)
            case .reading: ReadingPane(model: model)
            case .writing: WritingPane(model: model)
            case .notifications: NotificationsPane(model: model)
            case .ai: AIPane(model: model)
            case .shortcuts: ShortcutsPane(model: model)
            case .advanced: AdvancedPane(model: model)
            }
        case let .account(id):
            if let account = model.accounts.first(where: { $0.id == id }) {
                switch model.accountPage {
                case .account: AccountPageView(model: model, account: account).id(id)
                case .filters: FiltersPage(model: model, account: account).id(id)
                }
            }
        }
    }
}

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(GNToken.text3.color)
            TextField("Search settings", text: $text)
                .textFieldStyle(.plain)
                .font(GNFont.control)
                .foregroundStyle(GNToken.text.color)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(GNToken.text3.color) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 250, height: 34)
        .background(GNToken.bgSurface.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

/// "Remove <address>?": the account's spool in place of the app icon, text of the app.
struct RemoveAccountAlert: View {
    let account: RailAccount
    let tint: AccountTint
    /// Called with the state of the "revoke" checkbox.
    let confirm: (Bool) -> Void
    let cancel: () -> Void
    @State private var revokeAccess = false

    var body: some View {
        VStack(spacing: 14) {
            AccountSpool(.account(tint, initial: account.initial)).frame(width: 76, height: 50)
            Text("Remove \(account.email)?").font(GNFont.title).foregroundStyle(GNToken.text.color).multilineTextAlignment(.center)
            Text("Mail stays on Google's servers; gnative deletes its local copy and sign-in.")
                .font(GNFont.control)
                .foregroundStyle(GNToken.text2.color)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Also revoke gnative's access to this Google account", isOn: $revokeAccess)
                    .toggleStyle(.checkbox)
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                Text("This may sign out gnative on your other devices.")
                    .font(GNFont.hint)
                    .foregroundStyle(GNToken.text3.color)
                    .padding(.leading, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button("Cancel", action: cancel).buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Remove") { confirm(revokeAccess) }.buttonStyle(GNPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 340)
        .background(GNToken.bgRaised.color)
    }
}
