import AppKit
import GNCore
import GNDesign
import SwiftUI

/// The item in the macOS menu bar: the mark and the unread count. It is there with "Hide Dock icon" or "Show unread count in menu bar".
struct MenuBarLabel: View {
    let integration: SystemIntegration

    var body: some View {
        HStack(spacing: 3) {
            Image(nsImage: Self.mark)
            let text = MenuBarText.count(integration.main.totalUnread)
            if !text.isEmpty { Text(text) }
        }
    }

    private static let mark: NSImage = {
        let image = (NSApp?.applicationIconImage ?? NSImage()).copy() as? NSImage ?? NSImage()
        image.size = NSSize(width: 15, height: 15)
        image.isTemplate = false
        return image
    }()
}

/// The menu of the item: unread total, one row per account, the codes of the last 15 minutes, and the app's own commands.
struct MenuBarContent: View {
    let integration: SystemIntegration
    var now: Date = Date()
    var onAction: (MenuBarAction) -> Void

    enum MenuBarAction { case copy(LoginCodeArrival), newMessage, checkMail, openApp, settings, quit, openAccount(AccountID) }

    private var accounts: [RailAccount] { integration.main.accounts }
    private var codes: [LoginCodeArrival] { integration.recentCodes.current(now: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(MenuBarText.title(integration.main.totalUnread))
                .font(GNFont.title).foregroundStyle(GNToken.text.color).padding(.horizontal, 8).frame(height: 30, alignment: .leading)
            ForEach(accounts) { account in
                Button { onAction(.openAccount(account.id)) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(integration.main.tintFor(account.id).color).frame(width: 9, height: 9).accessibilityHidden(true)
                        Text(account.name).font(GNFont.control)
                        Spacer(minLength: 8)
                        Text(String(account.unread)).font(GNFont.mono).foregroundStyle(GNToken.text3.color)
                    }
                    .padding(.horizontal, 8).frame(height: GNSize.menuItem)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MenuRowStyle())
                .accessibilityLabel("\(account.name), \(account.unread) unread")
            }
            GNMenuDivider()
            Text(codes.isEmpty ? MenuBarText.noCodes : MenuBarText.codesHeader)
                .font(GNFont.control).foregroundStyle(GNToken.text3.color).padding(.horizontal, 8).frame(height: GNSize.menuItem, alignment: .leading)
            ForEach(codes, id: \.messageID) { arrival in
                Button { onAction(.copy(arrival)) } label: {
                    HStack(spacing: 8) {
                        if let code = arrival.displayCode {
                            Text(code).font(.system(size: 13, weight: .semibold, design: .monospaced))
                        } else {
                            Text(MenuBarText.signInLink).font(GNFont.control)
                        }
                        Spacer(minLength: 8)
                        Text(arrival.displayCode == nil ? arrival.sender : "\(arrival.sender) · Copy Code")
                            .font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1)
                    }
                    .padding(.horizontal, 8).frame(height: GNSize.menuItem)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MenuRowStyle())
            }
            GNMenuDivider()
            row("New Message") { onAction(.newMessage) }
            row("Check for Mail") { onAction(.checkMail) }
            GNMenuDivider()
            row("Open gnative") { onAction(.openApp) }
            row("Settings…") { onAction(.settings) }
            GNMenuDivider()
            row("Quit gnative") { onAction(.quit) }
        }
        .padding(6)
        .frame(width: 252)
        .background(GNToken.bgRaised.color)
    }

    private func row(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(GNFont.control).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: GNSize.menuItem, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowStyle())
    }
}

private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(GNToken.text.color)
            .background(
                configuration.isPressed ? GNToken.bgHover.color : .clear,
                in: RoundedRectangle(cornerRadius: GNRadius.menuItem, style: .continuous)
            )
    }
}
