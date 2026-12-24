import GNCore
import GNDesign
import SwiftUI

/// The list column (440 pt by default): header, search, scope or filters, the list, states and the toast host.
struct ThreadListColumn: View {
    @Bindable var model: MainWindowModel
    @FocusState private var searchFocused: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
            subheader
            cards
            ZStack {
                list
                if showsEmptyState { ListStateView(kind: emptyKind, tint: model.scopeTint, actions: stateActions) }
            }
            footer
        }
        .frame(maxHeight: .infinity)
        .onChange(of: model.searchFocusRequest) { searchFocused = true }
        .background(GNToken.bgSurface.color)
        .overlay(alignment: .bottom) { ToastHost(model: model).padding(.bottom, 30) }
        .background(
            Button("") { searchFocused = true }.keyboardShortcut("k", modifiers: .command).opacity(0).accessibilityHidden(true)
        )
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text(model.listTitle).font(GNFont.title).foregroundStyle(GNToken.text.color).lineLimit(1)
            Text(model.listSubtitle).font(GNFont.control).foregroundStyle(GNToken.text2.color).lineLimit(1)
            Spacer(minLength: 8)
            if model.isRefreshing {
                ProgressView().controlSize(.small).frame(width: 28, height: 28)
            } else {
                GNIconButton("arrow.clockwise", label: "Refresh") { Task { await model.refresh() } }
            }
            if !model.isSearching {
                GNIconButton("checkmark.circle", label: "Mark All as Read") { model.markAllRead() }
            }
            filterMenu
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $model.filter) {
                ForEach(ListFilter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Sort", selection: $model.sort) {
                ForEach(ListSort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: model.filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(GNToken.text2.color)
                .frame(width: GNSize.iconButton, height: GNSize.iconButton)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Filter")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(GNToken.text2.color)
            TextField(searchPrompt, text: $model.searchText)
                .textFieldStyle(.plain)
                .font(GNFont.body)
                .foregroundStyle(GNToken.text.color)
                .focused($searchFocused)
            if model.searchText.isEmpty {
                Text("⌘K").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
            } else {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(GNToken.text3.color)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous)
                .strokeBorder(model.isSearching || searchFocused ? GNToken.text2.color : GNToken.border.color)
        )
        .padding(.horizontal, 16)
    }

    private var searchPrompt: String {
        switch model.selection.scope {
        case .all: "Search all mail"
        case let .account(id): "Search \(model.account(id)?.name ?? "mail")"
        case let .view(id): "Search \(model.view(id)?.name ?? "view")"
        }
    }

    @ViewBuilder
    private var subheader: some View {
        HStack(spacing: 4) {
            if model.isSearching {
                Text("Search:").font(GNFont.control).foregroundStyle(GNToken.text3.color).padding(.trailing, 4)
                scopeTab("Inbox", .inbox)
                scopeTab("All Mail", .allMail)
                Spacer()
                if model.selection.scope.isUnified {
                    let count = model.scopeAccounts.count
                    Text(model.selection.scope == .all ? "all \(count) accounts" : "\(count) accounts")
                        .font(GNFont.control).foregroundStyle(GNToken.text3.color)
                }
            } else {
                ForEach(ListFilter.allCases, id: \.self) { filter in
                    Button { model.filter = filter } label: {
                        Text(filter.title)
                            .font(GNFont.control)
                            .foregroundStyle(model.filter == filter ? GNToken.text.color : GNToken.text2.color)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(model.filter == filter ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                sortMenu
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
    }

    /// "Newest ↓" on the right of the filter row.
    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: $model.sort) {
                ForEach(ListSort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Text("\(model.sort.title) \(model.sort.arrow)").font(GNFont.control).foregroundStyle(GNToken.text2.color)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Sort order")
    }

    private func scopeTab(_ title: String, _ scope: SearchMailboxScope) -> some View {
        Button { model.searchScope = scope } label: {
            Text(title)
                .font(GNFont.control)
                .foregroundStyle(model.searchScope == scope ? GNToken.text.color : GNToken.text2.color)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(model.searchScope == scope ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Offline and sign-in cards at the top of the list.
    @ViewBuilder
    private var cards: some View {
        if model.isOffline {
            StatusCard(
                title: "Offline",
                message: "You appear to be offline. Check your Wi-Fi or network cable; gnative reconnects on its own.",
                dot: GNToken.text3.color,
                buttonTitle: nil,
                action: {}
            )
        } else if let expired = model.expiredAccounts.first(where: { model.selection.includes($0.id) }) {
            StatusCard(
                title: "\(expired.name) needs you to sign in again",
                message: "Sign in again to keep syncing. Your mail stays readable.",
                dot: model.tintFor(expired.id).color,
                buttonTitle: "Sign in again",
                action: {}
            )
        }
    }

    // MARK: List

    private var items: [ThreadListItem] {
        let sections = ThreadGrouper.sections(model.selection.rows, now: model.now, calendar: model.calendar, newestFirst: model.sort == .newest)
        var result: [ThreadListItem] = []
        for section in sections {
            if !model.isSearching { result.append(.title(section.title)) }
            result += section.rows.map(ThreadListItem.row)
        }
        if model.isSearching, !model.selection.rows.isEmpty { result.append(.narrow(narrowSuggestions)) }
        return result
    }

    private var narrowSuggestions: [String] {
        let first = model.selection.rows.first
        let sender = first?.senderName.split(separator: " ").last.map { String($0).lowercased() } ?? "sender"
        return ["from:\(sender)", "has:attachment", "label:apartment-hunt"]
    }

    private var list: some View {
        ThreadListView(
            items: items,
            selected: model.selection.selected,
            now: model.now,
            calendar: model.calendar,
            searchTerm: model.isSearching ? model.searchText : "",
            tintFor: model.tintFor,
            actions: ThreadListActions(
                click: { key, flags in
                    if flags.contains(.command) {
                        model.selection.toggle(key)
                    } else if flags.contains(.shift) {
                        model.selection.extend(to: key)
                    } else {
                        model.selection.selectOnly(key)
                        // Double click opens the conversation in its own window (SW-32).
                        if NSApp.currentEvent?.clickCount == 2 {
                            openWindow(id: MessageWindowCommands.windowID, value: ConversationWindowID(key))
                        }
                    }
                },
                perform: { action, keys in model.perform(action, on: keys) },
                move: { model.selection.moveFocus(by: $0) },
                narrow: { model.searchText += " " + $0 },
                swipe: { model.swipe($0, delta: $1) },
                loadMore: { model.loadMore() },
                scrolled: { model.noteScroll() },
                key: { model.handleKey($0) }
            ),
            isLoadingMore: model.isLoadingMore
        )
        .opacity(model.isLoading ? 0 : 1)
        .overlay { if model.isLoading || (model.isOpeningMailbox && model.selection.rows.isEmpty) { LoadingSkeleton() } }
    }

    private var showsEmptyState: Bool { !model.isLoading && !model.isOpeningMailbox && model.selection.rows.isEmpty }

    private var emptyKind: ListStateKind {
        if model.isSearching { return .noResults }
        if model.filter == .unread { return .noUnread(mailbox: mailboxName) }
        return .empty(mailbox: mailboxName)
    }

    private var mailboxName: String {
        switch model.selection.mailbox {
        case let .system(box): box.title
        case let .label(account, id): model.labels[account]?.first { $0.id == id }?.name ?? "this label"
        }
    }

    private var stateActions: ListStateActions {
        ListStateActions(
            showUnread: { model.filter = .unread },
            showAll: { model.filter = .all },
            searchAllMail: { model.searchScope = .allMail }
        )
    }

    private var footer: some View {
        HStack {
            Text(footerText).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            Spacer()
            Text("J / K to move").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
        }
        .padding(.horizontal, 20)
        .frame(height: 36)
    }

    private var footerText: String {
        let count = model.selection.rows.count
        if model.isSearching { return "\(count) results in \(model.searchScope == .allMail ? "All Mail" : "Inbox")" }
        return count == 0 ? "" : "Showing \(count) threads"
    }
}

struct StatusCard: View {
    let title: String
    let message: String
    let dot: Color
    let buttonTitle: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(dot).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Text(message).font(GNFont.hint).foregroundStyle(GNToken.text2.color).fixedSize(horizontal: false, vertical: true)
                if let buttonTitle {
                    Button(buttonTitle, action: action).buttonStyle(GNPrimaryButtonStyle()).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
