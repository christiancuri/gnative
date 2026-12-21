import GNCore
import GNDesign
import SwiftUI

enum ListStateKind: Equatable {
    case empty(mailbox: String)
    case noUnread(mailbox: String)
    case noResults
}

struct ListStateActions {
    var showUnread: () -> Void
    var showAll: () -> Void
    var searchAllMail: () -> Void
}

/// Empty list, no unread, no results (HANDOFF-2 §4, Empty Inbox and States). The ring uses the account
/// colour when one account is selected and neutral `text-2` otherwise, and in the search and unread states.
struct ListStateView: View {
    let kind: ListStateKind
    let tint: AccountTint?
    let actions: ListStateActions

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().strokeBorder(ringColor, lineWidth: 2).frame(width: 64, height: 64)
                Image(systemName: symbol).font(.system(size: 24)).foregroundStyle(ringColor)
            }
            .padding(.bottom, 6)
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text(message).font(GNFont.control).foregroundStyle(GNToken.text2.color).multilineTextAlignment(.center).frame(maxWidth: 280)
            if let button { Button(button.title, action: button.action).buttonStyle(GNSecondaryButtonStyle()).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GNToken.bgSurface.color)
    }

    private var ringColor: Color {
        switch kind {
        case .empty: tint?.color ?? GNToken.text2.color
        case .noUnread, .noResults: GNToken.text2.color
        }
    }

    private var symbol: String {
        switch kind {
        case .empty: "tray"
        case .noUnread: "envelope.open"
        case .noResults: "magnifyingglass"
        }
    }

    private var title: String {
        switch kind {
        case let .empty(mailbox): "No messages in \(mailbox)"
        case let .noUnread(mailbox): "No unread messages in \(mailbox)"
        case .noResults: "No results"
        }
    }

    private var message: String {
        switch kind {
        case .empty: "Messages that land here will show up automatically."
        case .noUnread: "Turn off Show Unread to see everything in this mailbox."
        case .noResults: "Try a different search, or search all mailboxes."
        }
    }

    private var button: (title: String, action: () -> Void)? {
        switch kind {
        case .empty: nil
        case .noUnread: ("Show All", actions.showAll)
        case .noResults: ("Search All Mail", actions.searchAllMail)
        }
    }
}

/// Three skeleton rows while the first load runs.
struct LoadingSkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: 12) {
                    Circle().fill(GNToken.bgHover.color).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(GNToken.bgHover.color).frame(width: 140, height: 10)
                        Capsule().fill(GNToken.bgHover.color.opacity(0.6)).frame(height: 10)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 60)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityLabel("Loading…")
    }
}

/// One toast at a time at the foot of the list column.
struct ToastHost: View {
    let model: MainWindowModel

    var body: some View {
        if let toast = model.toasts.current {
            GNToast(
                toast.message,
                tint: toast.accountID.map(model.tintFor),
                actionTitle: toast.actionTitle,
                shortcut: toast.kind == .undoable ? "⌘Z" : nil,
                countdown: toast.kind == .sending ? model.toasts.remaining : nil,
                action: { model.toasts.performAction() }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(toast.id)
        }
    }
}
