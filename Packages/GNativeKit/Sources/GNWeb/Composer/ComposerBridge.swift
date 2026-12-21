import Foundation

/// The editor's formatting state under the cursor (the `state` message).
public struct EditorFormatState: Hashable, Sendable {
    public var bold = false
    public var italic = false
    public var underline = false
    public var strike = false
    public var unorderedList = false
    public var orderedList = false
    public var quote = false
    public var code = false
    public var alignment = "left"
    public var link: String?
    public var selectionIsCollapsed = true

    public init() {}
}

/// A message from `editor.js` (`window.webkit.messageHandlers.gnComposer`, a JSON string).
public enum ComposerBridgeMessage: Hashable, Sendable {
    case ready
    /// The user edited the body: schedule the draft.
    case change
    case empty(Bool)
    case state(EditorFormatState)
    /// Weight of the inline images, in bytes.
    case images(Int)
    /// "/" in an empty body or ⌘J: the user wants the AI bar.
    case aiBar

    /// `nil` for anything that is not one of the six known messages: a page cannot make the app do more.
    public static func parse(_ body: Any) -> ComposerBridgeMessage? {
        guard let text = body as? String, let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String else { return nil }
        switch type {
        case "ready": return .ready
        case "aiBar": return .aiBar
        case "change": return .change
        case "empty":
            return (object["empty"] as? Bool).map(ComposerBridgeMessage.empty)
        case "images":
            return (object["bytes"] as? NSNumber).map { .images(max($0.intValue, 0)) }
        case "state":
            guard let raw = object["state"] as? [String: Any] else { return nil }
            var state = EditorFormatState()
            state.bold = raw["bold"] as? Bool ?? false
            state.italic = raw["italic"] as? Bool ?? false
            state.underline = raw["underline"] as? Bool ?? false
            state.strike = raw["strike"] as? Bool ?? false
            state.unorderedList = raw["ul"] as? Bool ?? false
            state.orderedList = raw["ol"] as? Bool ?? false
            state.quote = raw["quote"] as? Bool ?? false
            state.code = raw["code"] as? Bool ?? false
            state.alignment = raw["align"] as? String ?? "left"
            state.link = raw["link"] as? String
            state.selectionIsCollapsed = raw["collapsed"] as? Bool ?? true
            return .state(state)
        default: return nil
        }
    }
}

/// Editor commands (`window.gnComposer.exec(name, argument)`).
public enum EditorCommand: String, Sendable {
    case bold, italic, underline, strike
    case ul, ol
    case link
    case removeFormat
    case undo, redo
    case insertText, insertHTML
    case bigger, smaller, dashedList, indent, outdent, quoteIncrease, quoteDecrease, code, codeBlock
}

/// Colours the editor page uses, as `#rrggbb` strings (GNDesign tokens, filled by the app for the appearance).
public struct ComposerTheme: Hashable, Sendable {
    public var text: String
    public var background: String
    public var muted: String
    public var rule: String
    public var link: String
    public var isDark: Bool

    public init(text: String, background: String, muted: String, rule: String, link: String, isDark: Bool) {
        self.text = text
        self.background = background
        self.muted = muted
        self.rule = rule
        self.link = link
        self.isDark = isDark
    }

    /// Declarations for the page's `:root` (only hex strings are accepted, nothing else reaches the page).
    var declarations: [String: String] {
        let values = ["--gn-text": text, "--gn-background": background, "--gn-muted": muted, "--gn-rule": rule, "--gn-link": link]
        return values.filter { Self.isHex($0.value) }
    }

    static func isHex(_ text: String) -> Bool {
        text.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil
    }
}

/// How the app asks `serializer.js` for the final HTML.
public struct SerializeOptions: Sendable {
    public var signatureHTML: String?
    public var signatureAfterQuote: Bool

    public init(signatureHTML: String? = nil, signatureAfterQuote: Bool = false) {
        self.signatureHTML = signatureHTML
        self.signatureAfterQuote = signatureAfterQuote
    }
}
