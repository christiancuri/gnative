import Foundation

/// How a message is drawn in the conversation.
public enum MessageDisplay: Hashable, Sendable {
    /// 40 pt row: avatar, name, snippet, date.
    case collapsed
    /// Open card with header, body and attachments.
    case card
}

/// One row of the conversation column, after the long-conversation rule.
public enum ConversationEntry: Hashable, Sendable, Identifiable {
    case message(id: String, display: MessageDisplay)
    /// "Show N earlier messages", with the people and the date range hidden behind it.
    case earlier(hiddenIDs: [String], participants: String, range: String)

    public var id: String {
        switch self {
        case let .message(id, _): id
        case let .earlier(hidden, _, _): "earlier-\(hidden.first ?? "")-\(hidden.count)"
        }
    }
}

/// Style of a segment of the conversation line (mirrors the design component without depending on it).
public enum LineStyle: Hashable, Sendable {
    case solid
    case dashed
}

/// State of the reply box, which decides the last segment of the line.
public enum ReplyState: Hashable, Sendable {
    /// Nothing typed: the line ends dashed at the reply box.
    case idle
    /// Text typed or box focused: the line reaches the box solid.
    case inProgress
    case sending
    case failed
    /// Offline: sends when the connection is back.
    case queuedOffline
}

/// What stays visible and how the line runs. Pure logic (the views only draw it).
public enum ConversationLayout {
    /// More than this many messages and the middle ones fold into "Show N earlier messages".
    public static let longThreshold = 5
    /// Messages kept at the end of a folded conversation: the two before the last (collapsed) and the last (open),
    /// as in design 60.
    public static let tailCount = 3

    /// Ids open as cards at first: only the most recent message. A reply draft of mine is a one-line row, never the card that opens: the
    /// last real message is (a conversation that is only drafts opens its last one).
    public static func initiallyOpen(_ messages: [ConversationMessage]) -> Set<String> {
        (messages.last { !$0.isDraft } ?? messages.last).map { [$0.id] } ?? []
    }

    /// The rows to draw. Short conversations show every message (collapsed, except the open ones). A long one shows
    /// the first message, the "earlier" row and the last three, unless `showEarlier` already unfolded it.
    public static func entries(
        messages: [ConversationMessage], open: Set<String>, showEarlier: Bool, calendar: Calendar
    ) -> [ConversationEntry] {
        func entry(_ message: ConversationMessage) -> ConversationEntry {
            .message(id: message.id, display: open.contains(message.id) ? .card : .collapsed)
        }
        guard messages.count > longThreshold, !showEarlier else { return messages.map(entry) }
        let hidden = Array(messages[1..<(messages.count - tailCount)])
        let first = hidden.first?.date ?? messages[0].date
        let last = hidden.last?.date ?? first
        let earlier = ConversationEntry.earlier(
            hiddenIDs: hidden.map(\.id),
            participants: ConversationFormatting.participantsText(hidden.map(\.sender)),
            range: "\(ConversationFormatting.shortDate(first, calendar: calendar)) to \(ConversationFormatting.shortDate(last, calendar: calendar))"
        )
        return [entry(messages[0]), earlier] + messages[(messages.count - tailCount)...].map(entry)
    }

    /// Segments of the line: one between each pair of consecutive rows, plus the one from the last row to the reply
    /// box. Solid between messages; the last one is dashed until a reply is under way. In a brand-new draft there
    /// is nothing sent yet, so everything is dashed.
    public static func line(rowCount: Int, reply: ReplyState, isNewDraft: Bool) -> [LineStyle] {
        guard rowCount > 0 else { return [] }
        if isNewDraft { return Array(repeating: .dashed, count: rowCount) }
        var segments = Array(repeating: LineStyle.solid, count: rowCount - 1)
        segments.append(reply == .idle ? .dashed : .solid)
        return segments
    }

    /// The conversation is only a draft of mine: nothing was sent.
    public static func isNewDraft(_ messages: [ConversationMessage]) -> Bool {
        !messages.isEmpty && messages.allSatisfy(\.isDraft)
    }
}
