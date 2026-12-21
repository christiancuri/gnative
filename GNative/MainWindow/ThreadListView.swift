import AppKit
import GNCore
import GNDesign
import SwiftUI

enum ThreadListItem: Hashable {
    case title(String)
    case row(ThreadRow)
    case narrow([String])

    var height: CGFloat {
        switch self {
        case .title: 28
        case .row: 60
        case .narrow: 84
        }
    }
}

/// Callbacks from the table to the model.
struct ThreadListActions {
    var click: (ThreadKey, NSEvent.ModifierFlags) -> Void
    var perform: (ThreadAction, [ThreadKey]) -> Void
    var move: (Int) -> Void
    var narrow: (String) -> Void
    /// A horizontal swipe on a row (the model maps it to the action chosen in Settings › List).
    var swipe: (ThreadKey, CGFloat) -> Void = { _, _ in }
    /// The list got close to its end: ask for the next page.
    var loadMore: () -> Void = {}
    /// A single-key shortcut (E archive, D trash, …) on the selected conversations; `true` when it was one.
    var key: (String) -> Bool = { _ in false }
}

/// The thread list in an `NSTableView` (cell reuse keeps long lists cheap). Rows are SwiftUI views hosted in
/// reusable cells; clicks, modifiers, the context menu, J/K and swipes are handled by the table itself.
struct ThreadListView: NSViewRepresentable {
    let items: [ThreadListItem]
    let selected: Set<ThreadKey>
    let now: Date
    let calendar: Calendar
    let searchTerm: String
    let tintFor: (AccountID) -> AccountTint
    let actions: ThreadListActions

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = GNTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = false
        table.style = .plain
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.coordinator = context.coordinator
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        context.coordinator.table = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(with: self)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: ThreadListView?
        weak var table: GNTableView?
        private var items: [ThreadListItem] = []
        private var lastSignature: Int?

        func update(with new: ThreadListView) {
            parent = new
            var hasher = Hasher()
            hasher.combine(new.items)
            hasher.combine(new.selected)
            hasher.combine(new.now)
            hasher.combine(new.searchTerm)
            let signature = hasher.finalize()
            guard signature != lastSignature else { return }
            lastSignature = signature
            items = new.items
            table?.reloadData()
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { items[row].height }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let parent, items.indices.contains(row) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? HostingCell) ?? HostingCell()
            cell.identifier = identifier
            if row >= items.count - 8 { DispatchQueue.main.async { parent.actions.loadMore() } }
            cell.host.rootView = AnyView(content(for: items[row], parent: parent))
            return cell
        }

        private func content(for item: ThreadListItem, parent: ThreadListView) -> some View {
            Group {
                switch item {
                case let .title(title):
                    ThreadGroupTitleView(title: title)
                case let .row(row):
                    ThreadRowView(
                        row: row,
                        tint: parent.tintFor(row.key.accountID),
                        isSelected: parent.selected.contains(row.key) && parent.selected.count == 1,
                        isChecked: parent.selected.contains(row.key) && parent.selected.count > 1,
                        now: parent.now,
                        calendar: parent.calendar,
                        searchTerm: parent.searchTerm,
                        snoozeUntil: Self.tomorrowMorning(after: parent.now, calendar: parent.calendar),
                        onAction: { parent.actions.perform($0, [row.key]) }
                    )
                case let .narrow(suggestions):
                    NarrowItDownView(suggestions: suggestions, onPick: parent.actions.narrow)
                }
            }
        }

        static func tomorrowMorning(after now: Date, calendar: Calendar) -> Date {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }

        // MARK: Events from GNTableView

        func rowItem(at row: Int) -> ThreadRow? {
            guard items.indices.contains(row), case let .row(thread) = items[row] else { return nil }
            return thread
        }

        func click(row: Int, flags: NSEvent.ModifierFlags) {
            guard let thread = rowItem(at: row) else { return }
            parent?.actions.click(thread.key, flags)
        }

        func contextMenu(row: Int) -> NSMenu? {
            guard let thread = rowItem(at: row), let parent else { return nil }
            let selected = parent.selected.contains(thread.key) ? Array(parent.selected) : [thread.key]
            let menu = NSMenu()
            func add(_ title: String, _ action: ThreadAction? = nil, key: String = "") {
                let item = ClosureMenuItem(title: title, keyEquivalent: key) { if let action { parent.actions.perform(action, selected) } }
                item.keyEquivalentModifierMask = []
                item.isEnabled = action != nil
                menu.addItem(item)
            }
            add("Reply", key: "r")
            add("Reply All", key: "a")
            add("Forward", key: "f")
            menu.addItem(.separator())
            add("Archive", .archive, key: "e")
            add("Move to Trash", .trash, key: "d")
            add("Report Spam", .reportSpam)
            menu.addItem(.separator())
            add(thread.isUnread ? "Mark as Read" : "Mark as Unread", thread.isUnread ? .markRead : .markUnread, key: "u")
            add(thread.isStarred ? "Remove Star" : "Add Star", thread.isStarred ? .unstar : .star, key: "s")
            add("Mark as Important")
            add(thread.isPinned ? "Unpin" : "Pin to Top", thread.isPinned ? .unpin : .pin)
            menu.addItem(.separator())
            add("Snooze", .snooze(until: Self.tomorrowMorning(after: parent.now, calendar: parent.calendar)))
            add("Move to…")
            add("Label…")
            menu.addItem(.separator())
            add("Filter Messages Like These…")
            add("Copy Gmail Link")
            add("Open in Gmail")
            return menu
        }

        func key(_ character: String) -> Bool {
            switch character {
            case "j": parent?.actions.move(1)
            case "k": parent?.actions.move(-1)
            default: return parent?.actions.key(character) ?? false
            }
            return true
        }

        /// Horizontal swipe on a row: right edge swipe archives, left swipe trashes.
        func swipe(row: Int, delta: CGFloat) {
            guard let thread = rowItem(at: row), abs(delta) > 90 else { return }
            parent?.actions.swipe(thread.key, delta)
        }
    }
}

final class HostingCell: NSTableCellView {
    let host = NSHostingView(rootView: AnyView(EmptyView()))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { handler() }
}

final class GNTableView: NSTableView {
    weak var coordinator: ThreadListView.Coordinator?
    private var swipeRow = -1
    private var swipeTotal: CGFloat = 0

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        coordinator?.click(row: row, flags: event.modifierFlags)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        coordinator?.contextMenu(row: row(at: convert(event.locationInWindow, from: nil)))
    }

    override func keyDown(with event: NSEvent) {
        if let characters = event.charactersIgnoringModifiers, coordinator?.key(characters) == true { return }
        switch event.keyCode {
        case 125: _ = coordinator?.key("j")
        case 126: _ = coordinator?.key("k")
        default: super.keyDown(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began {
            swipeRow = row(at: convert(event.locationInWindow, from: nil))
            swipeTotal = 0
        }
        if event.phase != [], abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            swipeTotal += event.scrollingDeltaX
            if event.phase == .ended || event.phase == .cancelled {
                coordinator?.swipe(row: swipeRow, delta: swipeTotal)
                swipeTotal = 0
            }
            return
        }
        super.scrollWheel(with: event)
    }
}
