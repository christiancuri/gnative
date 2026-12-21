import AppKit
import GNCore
import GNDesign
import SwiftUI

/// One folder the panel can open: a system mailbox of every account, or a label of one account.
struct FolderChoice: Identifiable, Hashable {
    var id: String
    var title: String
    var symbol: String
    /// The account of a label (its dot and name show on the right); `nil` for a system mailbox.
    var account: RailAccount?
    var scope: AccountScope
    var mailbox: MailboxSelection

    @MainActor
    static func all(in main: MainWindowModel) -> [FolderChoice] {
        let system = SystemMailbox.allCases.map {
            FolderChoice(id: "system-\($0.rawValue)", title: $0.title, symbol: $0.symbolName, account: nil, scope: main.selection.scope, mailbox: .system($0))
        }
        let labels = main.accounts.flatMap { account in
            (main.labels[account.id] ?? []).map {
                FolderChoice(
                    id: "label-\(account.id.rawValue)-\($0.id)", title: $0.name, symbol: "tag", account: account, scope: .account(account.id),
                    mailbox: .label(account.id, $0.id)
                )
            }
        }
        return system + labels
    }

    static func matching(_ query: String, in choices: [FolderChoice]) -> [FolderChoice] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return choices }
        return choices.filter { $0.title.localizedCaseInsensitiveContains(text) }
    }
}

private extension SystemMailbox {
    var symbolName: String {
        switch self {
        case .inbox: "tray"
        case .starred: "star"
        case .snoozed: "clock"
        case .sent: "paperplane"
        case .drafts: "doc"
        case .allMail: "archivebox"
        case .spam: "exclamationmark.octagon"
        case .trash: "trash"
        }
    }
}

/// ⇧⌘O: a 340 pt panel to type a folder name and jump to it, across accounts.
struct GoToFolderView: View {
    let choices: [FolderChoice]
    let tint: (AccountID) -> AccountTint
    let onChoose: (FolderChoice) -> Void
    let onCancel: () -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private var results: [FolderChoice] { FolderChoice.matching(query, in: choices) }

    var body: some View {
        VStack(spacing: 6) {
            TextField("Go to Folder", text: $query)
                .textFieldStyle(.plain)
                .font(GNFont.body)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                .focused($focused)
                .onSubmit { if results.indices.contains(highlighted) { onChoose(results[highlighted]) } }
                .onChange(of: query) { _, _ in highlighted = 0 }
                .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(results.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                .onKeyPress(.escape) { onCancel(); return .handled }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, choice in
                        row(choice, selected: index == highlighted).onTapGesture { onChoose(choice) }
                    }
                    if results.isEmpty { Text("No folders").font(GNFont.control).foregroundStyle(GNToken.text3.color).padding(12) }
                }
            }
            .frame(maxHeight: 280)
        }
        .gnOverlaySurface(radius: GNRadius.sheet)
        .frame(width: 340)
        .onAppear { focused = true }
    }

    private func row(_ choice: FolderChoice, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: choice.symbol).font(.system(size: 13)).frame(width: 16).foregroundStyle(GNToken.text2.color)
            Text(choice.title).font(GNFont.control).foregroundStyle(GNToken.text.color)
            Spacer(minLength: 8)
            if let account = choice.account {
                Circle().fill(tint(account.id).color).frame(width: 8, height: 8)
                Text(account.name).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: GNSize.menuItem)
        .background(selected ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: GNRadius.menuItem, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private final class FolderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class GoToFolderController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?

    func show(main: MainWindowModel) {
        panel?.close()
        let view = GoToFolderView(
            choices: FolderChoice.all(in: main), tint: main.tintFor,
            onChoose: { [weak self, weak main] choice in
                guard let main else { return }
                main.select(scope: choice.scope)
                main.select(mailbox: choice.mailbox)
                self?.close()
            },
            onCancel: { [weak self] in self?.close() }
        )
        let host = NSHostingView(rootView: view)
        host.setFrameSize(host.fittingSize)
        let panel = FolderPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .floating
        panel.delegate = self
        panel.identifier = NSUserInterfaceItemIdentifier("gn.gotofolder")
        if let parent = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.setFrameOrigin(NSPoint(x: parent.frame.midX - 170, y: parent.frame.maxY - 140 - panel.frame.height))
        } else {
            panel.center()
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}
