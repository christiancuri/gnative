import GNCore
import GNDesign
import SwiftUI

/// Account rail (76 pt): "all accounts" pinned on top, the accounts scroll in the middle (28 pt fade at
/// the cuts, "+" last), Draft with AI and Settings pinned at the bottom.
struct AccountRailView: View {
    let model: MainWindowModel
    var onAddAccount: () -> Void = {}
    var onDraftWithAI: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onSignIn: (RailAccount) -> Void = { _ in }

    @State private var hoverCard: AccountID?
    @State private var signInCard: AccountID?
    @State private var hoverTask: Task<Void, Never>?
    @State private var dropTarget: AccountID?

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 44) // room for the traffic lights (hidden title bar)
            if model.accounts.count > 1 {
                allAccountsItem.padding(.top, 8)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(model.accounts) { account in accountItem(account) }
                    AccountSpool(.add)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onAddAccount)
                        .accessibilityAddTraits(.isButton)
                        .padding(.bottom, 12)
                }
                .padding(.vertical, 14)
            }
            .mask(fadeMask)
            VStack(spacing: 4) {
                GNIconButton("sparkles", label: "Draft with AI", action: onDraftWithAI).frame(width: 40, height: 40)
                GNIconButton("slider.horizontal.3", label: "Settings", action: onOpenSettings).frame(width: 40, height: 40)
            }
            .padding(.bottom, 14)
            shortcuts
        }
        .frame(width: GNSize.rail)
        .frame(maxHeight: .infinity)
        .background(GNToken.bgRail.color)
    }

    private var fadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
        }
    }

    private var allAccountsItem: some View {
        let tints = model.accounts.prefix(3).map { model.tintFor($0.id) }
        return AccountSpool(.all(Array(tints)), isActive: model.selection.scope == .all, unread: model.totalUnread)
            .contentShape(Rectangle())
            .onTapGesture { model.select(scope: .all) }
            .help("All accounts")
            .accessibilityAddTraits(.isButton)
    }

    private func accountItem(_ account: RailAccount) -> some View {
        let tint = model.tintFor(account.id)
        let isActive = model.selection.scope == .account(account.id)
        return AccountSpool(
            .account(tint, initial: account.initial),
            status: status(of: account),
            isActive: isActive,
            unread: account.unread
        )
        .contentShape(Rectangle())
        .onTapGesture {
            hoverTask?.cancel()
            hoverCard = nil
            if account.connection == .signInExpired { signInCard = account.id } else { model.select(scope: .account(account.id)) }
        }
        .onHover { inside in hover(inside, account.id) }
        .popover(
            isPresented: Binding(get: { hoverCard == account.id }, set: { if !$0 { hoverCard = nil } }),
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .trailing
        ) { AccountHoverCard(account: account, tint: tint, index: model.accounts.firstIndex(of: account) ?? 0) }
        .popover(
            isPresented: Binding(get: { signInCard == account.id }, set: { if !$0 { signInCard = nil } }),
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .trailing
        ) {
            SignInAgainCard(account: account, tint: tint) {
                signInCard = nil
                onSignIn(account)
            }
        }
        .overlay(alignment: .top) {
            if dropTarget == account.id { Rectangle().fill(GNToken.text.color).frame(width: 40, height: 2).offset(y: -6) }
        }
        .draggable(account.id.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.first else { return false }
            model.moveAccount(AccountID(moved), before: account.id)
            return true
        } isTargeted: { targeted in
            dropTarget = targeted ? account.id : (dropTarget == account.id ? nil : dropTarget)
        }
        .contextMenu { AccountContextMenu(model: model, account: account, onSignIn: { onSignIn(account) }) }
        .accessibilityLabel(account.name)
    }

    private func status(of account: RailAccount) -> AccountSpoolStatus {
        switch account.connection {
        case .signInExpired: .signInExpired
        case .syncing: .syncing
        case .offline: .offline
        case .normal: model.isOffline ? .offline : .normal
        }
    }

    /// Hover card after 400 ms.
    private func hover(_ inside: Bool, _ id: AccountID) {
        hoverTask?.cancel()
        if inside {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { hoverCard = id }
            }
        } else if hoverCard == id {
            hoverCard = nil
        }
    }

    /// ⌃1…⌃9 and ⌃0: invisible buttons that carry the shortcuts.
    private var shortcuts: some View {
        ZStack {
            ForEach(0..<10, id: \.self) { index in
                Button("") { model.selectAccount(atRailIndex: index) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index))), modifiers: .control)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
}

struct AccountHoverCard: View {
    let account: RailAccount
    let tint: AccountTint
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(account.name).font(GNFont.title).foregroundStyle(GNToken.text.color)
                Spacer(minLength: 16)
                if index < 9 { Text("⌃\(index + 1)").font(GNFont.mono).foregroundStyle(GNToken.text3.color) }
            }
            Text(account.email).font(GNFont.control).foregroundStyle(GNToken.text2.color)
            Text(account.unread > 0 ? "\(account.unread) unread, synced just now" : "No unread, synced just now")
                .font(GNFont.hint)
                .foregroundStyle(GNToken.text3.color)
        }
        .padding(14)
        .frame(minWidth: 220, alignment: .leading)
        .background(GNToken.bgRaised.color)
    }
}

struct SignInAgainCard: View {
    let account: RailAccount
    let tint: AccountTint
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(tint.color).frame(width: 8, height: 8)
                Text("\(account.name) · \(account.email)").font(GNFont.hint).foregroundStyle(GNToken.text2.color)
            }
            Text("Google needs you to sign in again.").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text("Sign in again to keep syncing.").font(GNFont.control).foregroundStyle(GNToken.text2.color)
            Button("Sign in again", action: action).buttonStyle(GNPrimaryButtonStyle()).padding(.top, 4)
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .background(GNToken.bgRaised.color)
    }
}

/// Right-click menu of an account in the rail (HANDOFF-2 §5, item 3).
struct AccountContextMenu: View {
    let model: MainWindowModel
    let account: RailAccount
    let onSignIn: () -> Void

    var body: some View {
        Text(account.name)
        Text(account.email)
        Divider()
        Button("Mark All Messages as Read") {
            model.markAllRead(label: nil, account: account.id)
        }
        Button("Sync Now") { Task { await model.refresh() } }
        Button("Account Settings…") {}
        Menu("Thread Colour") {
            ForEach(AccountPalette.entries) { entry in
                Button(entry.name) { model.colors.setTint(entry.tint, for: account.id.rawValue) }
            }
        }
        if account.connection == .signInExpired { Button("Sign in again", action: onSignIn) }
        Divider()
        Button("Remove Account…", role: .destructive) {}
    }
}
