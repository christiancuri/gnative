import GNCore
import GNDesign
import SwiftUI

/// Sidebar (216 pt): header, Compose, system mailboxes, labels and the sync status.
struct SidebarView: View {
    let model: MainWindowModel
    var onCompose: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    composeButton.padding(.bottom, 10)
                    ForEach(model.scopedMailboxes) { item in mailboxRow(item) }
                    labelsSection.padding(.top, 14)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            SyncStatusFooter(status: model.syncStatus, now: model.now, calendar: model.calendar) {
                Task { await model.refresh() }
            }
        }
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(GNToken.bgSide.color)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.sidebarTitle).font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text(model.sidebarSubtitle).font(GNFont.hint).foregroundStyle(GNToken.text2.color)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.horizontal, 16)
    }

    private var composeButton: some View {
        Button(action: onCompose) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil").font(.system(size: 14))
                Text("Compose").font(GNFont.control)
                Spacer()
                Text("C").font(GNFont.mono)
                    .frame(width: 18, height: 18)
                    .background(GNToken.onBtn.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .foregroundStyle(GNToken.onBtn.color)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(GNToken.btn.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("n", modifiers: .command)
    }

    private func mailboxRow(_ item: MailboxItem) -> some View {
        let isSelected = model.selection.mailbox == .system(item.mailbox)
        return SidebarRow(isSelected: isSelected) {
            Image(systemName: item.mailbox.symbol).font(.system(size: 14)).frame(width: 20)
            Text(item.mailbox.title).font(GNFont.control)
            Spacer(minLength: 4)
            counts(for: item)
        } action: {
            model.select(mailbox: .system(item.mailbox))
        }
    }

    @ViewBuilder
    private func counts(for item: MailboxItem) -> some View {
        if item.mailbox.showsPerAccountCounts, model.selection.scope.isUnified {
            HStack(spacing: 6) {
                ForEach(item.counts.filter { cappedCount($0.count) != nil }, id: \.accountID) { count in
                    Text(cappedCount(count.count) ?? "")
                        .font(GNFont.mono.weight(.semibold))
                        .foregroundStyle(model.tintFor(count.accountID).color)
                }
            }
        } else {
            let value = model.selection.scope.isUnified ? item.total : item.counts.first { model.selection.includes($0.accountID) }?.count ?? 0
            if let text = cappedCount(value) {
                Text(text).font(GNFont.mono).foregroundStyle(GNToken.text3.color)
            }
        }
    }

    // MARK: Labels

    @ViewBuilder
    private var labelsSection: some View {
        let favorites = model.labels.values.flatMap { $0 }.filter(\.isFavorite).filter { model.selection.includes($0.accountID) }
        if !favorites.isEmpty {
            sectionTitle("Favorites")
            ForEach(favorites) { label in labelRow(label, showsDot: true) }
            Spacer().frame(height: 10)
        }
        switch model.selection.scope {
        case let .account(id):
            HStack {
                sectionTitle("Labels")
                Spacer()
                Image(systemName: "plus").font(.system(size: 12)).foregroundStyle(GNToken.text3.color).padding(.trailing, 10)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(model.labels[id] ?? []) { label in labelRow(label, showsDot: false) }
            }
        case .all, .view:
            // "All accounts" lists every account; a view only its members.
            sectionTitle("Labels by account")
            ForEach(model.scopeAccounts) { account in accountGroup(account) }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(GNFont.control).foregroundStyle(GNToken.text2.color).padding(.horizontal, 10).padding(.bottom, 4)
    }

    private func accountGroup(_ account: RailAccount) -> some View {
        let expanded = model.expandedAccounts.contains(account.id)
        let labels = model.labels[account.id] ?? []
        return VStack(alignment: .leading, spacing: 0) {
            SidebarRow(isSelected: false) {
                Circle().fill(model.tintFor(account.id).color).frame(width: 8, height: 8).frame(width: 20)
                Text(account.name).font(GNFont.control)
                Spacer()
                if expanded {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                } else {
                    Text("\(labels.count) labels").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
            } action: {
                if expanded { model.expandedAccounts.remove(account.id) } else { model.expandedAccounts.insert(account.id) }
            }
            if expanded { ForEach(labels) { label in labelRow(label, showsDot: false) } }
        }
    }

    private func labelRow(_ label: SidebarLabel, showsDot: Bool) -> some View {
        let isSelected = model.selection.mailbox == .label(label.accountID, label.id)
        let color = label.colorHex.flatMap(GNRGB.init(hex:)).map { Color(nsColor: $0.nsColor) } ?? GNToken.text3.color
        return SidebarRow(isSelected: isSelected) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 10, height: 10)
                .frame(width: 20)
                .padding(.leading, CGFloat(label.depth) * 16 + 10)
            Text(label.name).font(GNFont.control)
            Spacer(minLength: 4)
            if showsDot { Circle().fill(model.tintFor(label.accountID).color).frame(width: 6, height: 6) }
            if let text = cappedCount(label.unread) { Text(text).font(GNFont.mono).foregroundStyle(GNToken.text3.color) }
        } action: {
            model.select(mailbox: .label(label.accountID, label.id))
        }
        .contextMenu { LabelContextMenu(model: model, label: label) }
    }
}

struct SidebarRow<Content: View>: View {
    let isSelected: Bool
    let content: Content
    let action: () -> Void
    @State private var isHovering = false

    init(isSelected: Bool, @ViewBuilder content: () -> Content, action: @escaping () -> Void) {
        self.isSelected = isSelected
        self.content = content()
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { content }
                .foregroundStyle(isSelected ? GNToken.text.color : GNToken.text2.color)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    isSelected ? GNToken.bgHover.color : (isHovering ? GNToken.bgHover.color.opacity(0.5) : .clear),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Right-click menu of a label (HANDOFF-2 §4, Sidebar Label Menu).
struct LabelContextMenu: View {
    let model: MainWindowModel
    let label: SidebarLabel

    var body: some View {
        Button("Mark All Messages as Read") { model.markAllRead(label: label.id, account: label.accountID) }
        Button(label.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            model.setFavorite(!label.isFavorite, label: label.id, account: label.accountID)
            Task { await model.loadAll() }
        }
        Divider()
        Button("New Label…") { model.labelSheet = .create(account: label.accountID, parent: nil) }
        Button("Rename Label…") { model.labelSheet = .rename(label) }
        Button("Delete Label…", role: .destructive) { model.labelSheet = .delete(label) }
    }
}

/// Sync status line at the foot of the sidebar.
struct SyncStatusFooter: View {
    let status: SyncStatus
    let now: Date
    let calendar: Calendar
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(GNToken.border.color).frame(height: 1)
            HStack(spacing: 8) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                label
                Spacer(minLength: 0)
                if case .failed = status {
                    Button("Retry", action: retry).buttonStyle(.plain).font(GNFont.hint).foregroundStyle(GNToken.text.color)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            if case let .syncing(done, total) = status, total > 0 {
                GeometryReader { proxy in
                    Rectangle().fill(GNToken.btn.color).frame(width: proxy.size.width * CGFloat(done) / CGFloat(total))
                }
                .frame(height: 3)
                .background(GNToken.bgHover.color)
            }
        }
    }

    /// The status text; the rate-limit countdown ticks every second.
    @ViewBuilder private var label: some View {
        if case let .waiting(until?) = status {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(SyncWaitingText.make(until: until, now: context.date)).font(GNFont.hint).foregroundStyle(GNToken.text2.color).lineLimit(1)
            }
        } else {
            Text(text).font(GNFont.hint).foregroundStyle(GNToken.text2.color).lineLimit(1)
        }
    }

    private var dotColor: Color {
        switch status {
        case .synced: GNToken.ok.color
        case .syncing: GNToken.text2.color
        case .waiting: GNToken.accA.color
        case .offline: GNToken.text3.color
        case .failed: GNToken.danger.color
        }
    }

    private var text: String {
        switch status {
        case .synced: "Synced just now"
        case let .syncing(done, total): total > 0 ? "Syncing \(done) of \(total)" : "Syncing…"
        case let .offline(last):
            last.map { "Offline, last synced \(ThreadDateFormatter.text(for: $0, now: $0, calendar: calendar))" } ?? "Offline"
        case let .failed(message): message
        case .waiting: "Waiting for Gmail…"
        }
    }
}
