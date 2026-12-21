import Foundation

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = KeyModifiers(rawValue: 1)
    public static let option = KeyModifiers(rawValue: 2)
    public static let control = KeyModifiers(rawValue: 4)
    public static let shift = KeyModifiers(rawValue: 8)
}

/// What a shortcut does. Account switching is separate from the three sets: ⌃1…⌃9 and ⌃0 are always on.
public enum ShortcutCommand: Hashable, Sendable {
    case newMessage, reply, replyAll, forward
    case archive, trash, markUnread, star, moveTo, editLabels
    case nextConversation, previousConversation
    case messageSearch, goToFolder
    case goInbox, goStarred, goDrafts, goSent, goAllMail, goSpam, goTrash
    case switchAccount(Int)
    case showAllAccounts
}

/// A key and its modifiers. `key` is the character as typed without modifiers ("e", "1", "⌫").
public struct KeyStroke: Hashable, Sendable {
    public var key: String
    public var modifiers: KeyModifiers

    public init(_ key: String, _ modifiers: KeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// One binding. A Gmail chord is `g` then `i`: `stroke` is the first key and `then` the second.
public struct ShortcutBinding: Hashable, Sendable {
    public var command: ShortcutCommand
    public var stroke: KeyStroke
    public var then: String?

    public init(_ command: ShortcutCommand, _ stroke: KeyStroke, then: String? = nil) {
        self.command = command
        self.stroke = stroke
        self.then = then
    }

    /// What a binding is looked up by.
    public struct Key: Hashable, Sendable {
        public var stroke: KeyStroke
        public var then: String?

        public init(stroke: KeyStroke, then: String? = nil) {
            self.stroke = stroke
            self.then = then
        }
    }

    /// Single plain keys only apply with the list or the conversation focused, never in a text field.
    public var isSingleKey: Bool { stroke.modifiers.isEmpty }
}

public enum ShortcutTable {
    private static let cmd = KeyModifiers.command

    /// The menu shortcuts (gnative's own set, ported from the legacy menu).
    private static let menu: [ShortcutBinding] = [
        ShortcutBinding(.newMessage, KeyStroke("n", cmd)),
        ShortcutBinding(.reply, KeyStroke("r", cmd)),
        ShortcutBinding(.replyAll, KeyStroke("r", [cmd, .shift])),
        ShortcutBinding(.forward, KeyStroke("f", [cmd, .shift])),
        ShortcutBinding(.archive, KeyStroke("a", [cmd, .control])),
        ShortcutBinding(.trash, KeyStroke("⌫", cmd)),
        ShortcutBinding(.markUnread, KeyStroke("u", [cmd, .shift])),
        ShortcutBinding(.star, KeyStroke("l", [cmd, .shift])),
        ShortcutBinding(.editLabels, KeyStroke("l", cmd)),
        ShortcutBinding(.moveTo, KeyStroke("m", [cmd, .shift])),
        ShortcutBinding(.messageSearch, KeyStroke("f", [cmd, .option])),
        ShortcutBinding(.goToFolder, KeyStroke("o", [cmd, .shift])),
        ShortcutBinding(.goInbox, KeyStroke("1", cmd)),
        ShortcutBinding(.goStarred, KeyStroke("2", cmd)),
        ShortcutBinding(.goDrafts, KeyStroke("3", cmd)),
        ShortcutBinding(.goSent, KeyStroke("4", cmd)),
        ShortcutBinding(.goAllMail, KeyStroke("5", cmd)),
        ShortcutBinding(.goSpam, KeyStroke("6", cmd)),
        ShortcutBinding(.goTrash, KeyStroke("7", cmd)),
    ]

    /// Apple Mail's set: the menu keys plus Mail's next and previous message.
    private static let appleMail: [ShortcutBinding] = menu + [
        ShortcutBinding(.nextConversation, KeyStroke("]", cmd)),
        ShortcutBinding(.previousConversation, KeyStroke("[", cmd)),
    ]

    /// Gmail's single keys and `g` chords, on top of the menu.
    private static let gmail: [ShortcutBinding] = menu + [
        ShortcutBinding(.newMessage, KeyStroke("c")),
        ShortcutBinding(.reply, KeyStroke("r")),
        ShortcutBinding(.replyAll, KeyStroke("a")),
        ShortcutBinding(.forward, KeyStroke("f")),
        ShortcutBinding(.archive, KeyStroke("e")),
        ShortcutBinding(.trash, KeyStroke("#")),
        ShortcutBinding(.nextConversation, KeyStroke("j")),
        ShortcutBinding(.previousConversation, KeyStroke("k")),
        ShortcutBinding(.star, KeyStroke("s")),
        ShortcutBinding(.markUnread, KeyStroke("u")),
        ShortcutBinding(.messageSearch, KeyStroke("/")),
        ShortcutBinding(.goInbox, KeyStroke("g"), then: "i"),
        ShortcutBinding(.goStarred, KeyStroke("g"), then: "s"),
        ShortcutBinding(.goDrafts, KeyStroke("g"), then: "d"),
        ShortcutBinding(.goSent, KeyStroke("g"), then: "t"),
        ShortcutBinding(.goAllMail, KeyStroke("g"), then: "a"),
    ]

    /// ⌃1…⌃9 switch to the n-th account in the bar and ⌃0 shows all of them, in every set.
    public static let accounts: [ShortcutBinding] =
        (1...9).map { ShortcutBinding(.switchAccount($0), KeyStroke(String($0), .control)) }
            + [ShortcutBinding(.showAllAccounts, KeyStroke("0", .control))]

    public static func bindings(for set: ShortcutSet) -> [ShortcutBinding] {
        switch set {
        case .gnative: menu + accounts
        case .appleMail: appleMail + accounts
        case .gmail: gmail + accounts
        }
    }

    public static func command(for stroke: KeyStroke, then: String? = nil, in set: ShortcutSet) -> ShortcutCommand? {
        bindings(for: set).first { $0.stroke == stroke && $0.then == then }?.command
    }

    /// Strokes that start a chord in the set (a key that waits for a second one).
    public static func chordPrefixes(in set: ShortcutSet) -> Set<KeyStroke> {
        Set(bindings(for: set).filter { $0.then != nil }.map(\.stroke))
    }
}
