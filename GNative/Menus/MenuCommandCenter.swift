import AppKit
import GNCore
import Observation
import SwiftUI

/// What the menu bar and the single keys can ask for. `shortcut` commands take their keys from the chosen set; the others have fixed keys.
enum AppCommand: Hashable {
    case shortcut(ShortcutCommand)
    case addAccount, synchronize, markAllRead, reportSpam, markImportant
    case newLabel, newView, attachFiles, exportPDF, insertTemplate, includeOriginalAttachments
    case forwardAsAttachment, openInGmail, copyLink, copyGmailLink, filterLikeThese, sendAgain, sendAndArchive
    case printConversation, addLink, clearFormatting
    case rawSource, expandMessages, lightBackground, showFormatBar, ccField, bccField, toggleSidebar, toggleViewingPane
    case filter(ListFilter)
    case format(FormatAction)
    case help(HelpLink)
}

enum FormatAction: String, CaseIterable, Hashable {
    case bold, italic, underline, bigger, smaller
    case bulletedList, dashedList, numberedList
    case indent, outdent, quoteIncrease, quoteDecrease, codeInline, codeBlock
}

enum HelpLink: Hashable { case faqs, feedback, support, acknowledgements }

/// The one place where a menu item, a single key or a button finds what to run. A command is enabled only while a handler is registered
/// for it: the owner of the screen that can do it (the reader, the composer, the list) registers it on appearing and removes it on leaving.
/// The menus read `handlers`, so an item turns on and off with the screen.
@MainActor
@Observable
final class MenuCommandCenter {
    private(set) var handlers: [AppCommand: @MainActor () -> Void] = [:]
    /// Optional "is there something to act on" checks. They read observable state, so the menus follow the selection.
    @ObservationIgnored private var conditions: [AppCommand: @MainActor () -> Bool] = [:]

    func register(_ command: AppCommand, enabled: (@MainActor () -> Bool)? = nil, _ handler: @escaping @MainActor () -> Void) {
        handlers[command] = handler
        conditions[command] = enabled
    }

    func unregister(_ command: AppCommand) {
        handlers[command] = nil
        conditions[command] = nil
    }

    func isEnabled(_ command: AppCommand) -> Bool { handlers[command] != nil && (conditions[command]?() ?? true) }

    @discardableResult
    func perform(_ command: AppCommand) -> Bool {
        guard isEnabled(command), let handler = handlers[command] else { return false }
        handler()
        return true
    }
}

extension KeyStroke {
    /// The SwiftUI key equivalent of a stroke, `nil` for a key the menu cannot take.
    var keyboardShortcut: KeyboardShortcut? {
        let equivalent: KeyEquivalent
        switch key {
        case "⌫": equivalent = .delete
        case "↩": equivalent = .return
        case let text where text.count == 1: equivalent = KeyEquivalent(Character(text))
        default: return nil
        }
        var flags: EventModifiers = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return KeyboardShortcut(equivalent, modifiers: flags)
    }
}
