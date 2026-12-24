import AppKit
import GNCore
import SwiftUI

/// The menu bar of the app: gnative, File, Edit, Format, View, Go, Message, Window and Help (the legacy nine), without Customize Toolbar.
/// System menus (Cut, Copy, Paste, Window list, Hide) stay the system's; what is added or replaced here takes its keys from the shortcut
/// set chosen in Settings, so changing the set rebuilds the menus. An item is on only while something can do it (`MenuCommandCenter`).
struct AppMenuCommands: Commands {
    let center: MenuCommandCenter
    let main: MainWindowModel
    let composer: ComposerHub
    @Environment(\.openWindow) private var openWindow

    private var set: ShortcutSet { main.shortcutSet }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            item("Add Account…", .addAccount)
            item("Synchronize Accounts", .synchronize)
        }
        CommandGroup(replacing: .newItem) {
            command("New Message", .newMessage)
            // The two windows' commands that lived after the system's "New Window" group, which this group replaces.
            Button("New Message in Window") { openWindow(id: ComposerHub.windowSceneID, value: composer.newWindowModel()) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Open in New Window") {
                if let key = main.selection.focused { openWindow(id: MessageWindowCommands.windowID, value: ConversationWindowID(key)) }
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(main.selection.focused == nil)
            item("New Label…", .newLabel)
            item("New View…", .newView)
            item("Attach Files…", .attachFiles, key: KeyStroke("a", [.command, .shift]))
            Divider()
            item("Export as PDF…", .exportPDF)
        }
        CommandGroup(replacing: .printItem) {
            item("Print…", .printConversation, key: KeyStroke("p", .command))
        }
        CommandGroup(after: .textEditing) {
            Divider()
            command("Message Search", .messageSearch)
            item("Insert Template…", .insertTemplate, key: KeyStroke("/", .command))
            item("Include Original Attachments in Reply", .includeOriginalAttachments)
        }
        CommandGroup(replacing: .textFormatting) {
            formatMenu
        }
        CommandGroup(after: .toolbar) {
            Divider()
            item("Raw Source", .rawSource, key: KeyStroke("u", [.command, .option]))
            item("Expand Messages", .expandMessages, key: KeyStroke("e", [.command, .shift]))
            item("Show with Light Background", .lightBackground, key: KeyStroke("l", [.command, .control]))
            Divider()
            item("Show Format Bar", .showFormatBar)
            item("Cc Address Field", .ccField, key: KeyStroke("c", [.command, .control]))
            item("Bcc Address Field", .bccField, key: KeyStroke("b", [.command, .control]))
            Divider()
            Menu("Filter") {
                item("Unread", .filter(.unread))
                item("Starred", .filter(.starred))
                item("Has Attachments", .filter(.hasFiles))
                item("All", .filter(.all))
            }
            Divider()
            item("Hide Sidebar", .toggleSidebar, key: KeyStroke("s", [.command, .control]))
            item("Hide Viewing Pane", .toggleViewingPane, key: KeyStroke("v", [.command, .control]))
        }
        CommandMenu("Go") {
            command("Inbox", .goInbox)
            command("Starred", .goStarred)
            command("Drafts", .goDrafts)
            command("Sent", .goSent)
            command("All Mail", .goAllMail)
            command("Spam", .goSpam)
            command("Trash", .goTrash)
            Divider()
            command("Next Conversation", .nextConversation)
            command("Previous Conversation", .previousConversation)
            Divider()
            command("Go to Folder…", .goToFolder)
            Divider()
            command("All Accounts", .showAllAccounts)
            ForEach(Array(main.accounts.prefix(9).enumerated()), id: \.element.id) { index, account in
                command(account.name, .switchAccount(index + 1))
            }
        }
        CommandMenu("Message") {
            command("Mark as Unread", .markUnread)
            item("Mark All as Read", .markAllRead, key: KeyStroke("u", [.command, .shift, .option]))
            command("Add Star", .star)
            item("Mark as Important", .markImportant)
            Divider()
            command("Archive", .archive)
            command("Move to Trash", .trash)
            item("Report Spam", .reportSpam, key: KeyStroke("⌫", [.command, .control]))
            Divider()
            command("Edit Labels…", .editLabels)
            command("Move to…", .moveTo)
            Divider()
            command("Reply", .reply)
            command("Reply All", .replyAll)
            command("Forward", .forward)
            item("Forward as Attachment", .forwardAsAttachment)
            Divider()
            item("Open in Gmail", .openInGmail, key: KeyStroke("g", [.command, .control]))
            item("Copy Link", .copyLink)
            item("Copy Gmail Link", .copyGmailLink)
            Divider()
            item("Filter Messages Like These…", .filterLikeThese)
            Divider()
            item("Send Again", .sendAgain, key: KeyStroke("↩", .command))
            item("Send and Archive", .sendAndArchive, key: KeyStroke("↩", [.command, .shift]))
        }
        CommandGroup(replacing: .help) {
            item("FAQs", .help(.faqs))
            Divider()
            item("Send Feedback…", .help(.feedback))
            item("Contact Support", .help(.support))
            Divider()
            item("Acknowledgements", .help(.acknowledgements))
        }
    }

    // MARK: Items

    /// A command whose key comes from the shortcut set.
    private func command(_ title: String, _ command: ShortcutCommand) -> some View {
        let key = AppMenu.shortcut(for: command, in: set)?.keyboardShortcut
        return item(title, .shortcut(command), shortcut: key)
    }

    private func item(_ title: String, _ command: AppCommand, key: KeyStroke? = nil) -> some View {
        item(title, command, shortcut: key?.keyboardShortcut)
    }

    @ViewBuilder
    private func item(_ title: String, _ command: AppCommand, shortcut: KeyboardShortcut?) -> some View {
        // A key is claimed only while the item is on, so a disabled item never swallows a key a view uses for something else.
        if let shortcut, center.isEnabled(command) {
            Button(title) { center.perform(command) }.keyboardShortcut(shortcut)
        } else {
            Button(title) { center.perform(command) }.disabled(!center.isEnabled(command))
        }
    }

    private var formatMenu: some View {
        Group {
            item("Bold", .format(.bold), key: KeyStroke("b", .command))
            item("Italic", .format(.italic), key: KeyStroke("i", .command))
            item("Underline", .format(.underline), key: KeyStroke("u", .command))
            Divider()
            item("Bigger", .format(.bigger), key: KeyStroke("+", .command))
            item("Smaller", .format(.smaller), key: KeyStroke("-", .command))
            Divider()
            item("Add Link…", .addLink, key: KeyStroke("k", .command))
            item("Clear Formatting", .clearFormatting, key: KeyStroke("\\", .command))
            Divider()
            Menu("Lists") {
                item("Insert Bulleted List", .format(.bulletedList))
                item("Insert Dashed List", .format(.dashedList))
                item("Insert Numbered List", .format(.numberedList))
            }
            Menu("Code") {
                item("Inline", .format(.codeInline), key: KeyStroke("i", [.command, .shift]))
                item("Block", .format(.codeBlock), key: KeyStroke("b", [.command, .shift]))
            }
            Divider()
            Menu("Indentation") {
                // Apple Mail's set uses ⌘] and ⌘[ for the next and the previous conversation.
                item("Indent", .format(.indent), key: set == .appleMail ? nil : KeyStroke("]", .command))
                item("Outdent", .format(.outdent), key: set == .appleMail ? nil : KeyStroke("[", .command))
            }
            Menu("Quote Level") {
                item("Increase", .format(.quoteIncrease), key: KeyStroke("'", .command))
                item("Decrease", .format(.quoteDecrease), key: KeyStroke("'", [.command, .option]))
            }
        }
    }
}
