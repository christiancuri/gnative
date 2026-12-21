import Foundation

/// How the menu bar gets its key equivalents from the chosen shortcut set. Single keys and `g` chords are not menu equivalents (they must
/// not steal typing in a text field): the key monitor handles them.
public enum AppMenu {
    /// The menu key of a command in a set: the first binding that has a modifier and is not a chord.
    public static func shortcut(for command: ShortcutCommand, in set: ShortcutSet) -> KeyStroke? {
        ShortcutTable.bindings(for: set).first { $0.command == command && !$0.stroke.modifiers.isEmpty && $0.then == nil }?.stroke
    }

    /// Menu keys that are already taken by the system or by the app's fixed menus.
    public static let reserved: Set<KeyStroke> = [
        KeyStroke("q", .command), KeyStroke("w", .command), KeyStroke("h", .command), KeyStroke("m", .command),
        KeyStroke(",", .command), KeyStroke("c", .command), KeyStroke("v", .command), KeyStroke("x", .command),
        KeyStroke("a", .command), KeyStroke("z", .command), KeyStroke("p", .command), KeyStroke("o", .command),
        KeyStroke("k", .command),
    ]

    /// Two commands on the same menu key, or a command on a reserved one. Empty when the set is clean.
    public static func collisions(in set: ShortcutSet) -> [KeyStroke] {
        var seen: [KeyStroke: ShortcutCommand] = [:]
        var clashes: [KeyStroke] = []
        for binding in ShortcutTable.bindings(for: set) where !binding.stroke.modifiers.isEmpty && binding.then == nil {
            if let existing = seen[binding.stroke], existing != binding.command { clashes.append(binding.stroke) }
            seen[binding.stroke] = binding.command
            if reserved.contains(binding.stroke) { clashes.append(binding.stroke) }
        }
        return clashes
    }

    /// The text of a key equivalent as the menu shows it ("⇧⌘R").
    public static func display(_ stroke: KeyStroke) -> String {
        var text = ""
        if stroke.modifiers.contains(.control) { text += "⌃" }
        if stroke.modifiers.contains(.option) { text += "⌥" }
        if stroke.modifiers.contains(.shift) { text += "⇧" }
        if stroke.modifiers.contains(.command) { text += "⌘" }
        return text + stroke.key.uppercased()
    }
}

/// What a Focus mode lets the app show: nothing set means every account.
public struct FocusFilterState: Equatable, Sendable {
    public var visibleAccounts: Set<AccountID>?

    public init(visibleAccounts: Set<AccountID>? = nil) { self.visibleAccounts = visibleAccounts }

    public func isVisible(_ id: AccountID) -> Bool { visibleAccounts?.contains(id) ?? true }

    /// Notifications follow the same filter.
    public func allowsNotifications(for id: AccountID) -> Bool { isVisible(id) }

    public func filter(_ ids: [AccountID]) -> [AccountID] { ids.filter(isVisible) }
}
