import Foundation

/// Dates, sizes and short texts of the reader. Pure functions with the clock and calendar passed in.
public enum ConversationFormatting {
    /// "Today 09:12", "Thu 16:40", "Dec 2 10:14" (older than a week, or the future).
    public static func messageDate(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = timeText(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        let start = calendar.startOfDay(for: now)
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: start), date >= weekAgo, date < start {
            return "\(format(date, "EEE", calendar)) \(time)"
        }
        return "\(format(date, "MMM d", calendar)) \(time)"
    }

    /// "Dec 2" for the ranges of "Show N earlier messages".
    public static func shortDate(_ date: Date, calendar: Calendar) -> String { format(date, "MMM d", calendar) }

    /// "Thursday" within the last week, else "Dec 2": the end of "3 messages since Thursday".
    public static func sinceText(_ date: Date, now: Date, calendar: Calendar) -> String {
        let start = calendar.startOfDay(for: now)
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: start), date >= weekAgo { return format(date, "EEEE", calendar) }
        return format(date, "MMM d", calendar)
    }

    /// "3 messages since Thursday"; empty for a single message.
    public static func messageCountText(_ messages: [ConversationMessage], now: Date, calendar: Calendar) -> String {
        guard messages.count > 1, let first = messages.map(\.date).min() else { return "" }
        return "\(messages.count) messages since \(sinceText(first, now: now, calendar: calendar))"
    }

    /// "Snoozed until Mon, Dec 21 at 08:00".
    public static func snoozeText(_ date: Date, calendar: Calendar) -> String {
        "Snoozed until \(format(date, "EEE, MMM d", calendar)) at \(timeText(date, calendar: calendar))"
    }

    public static func timeText(_ date: Date, calendar: Calendar) -> String { format(date, "HH:mm", calendar) }

    /// "to me", "to me, Rui".
    public static func recipientSummary(to: [ConversationParticipant], cc: [ConversationParticipant]) -> String {
        let people = to + cc
        guard !people.isEmpty else { return "to nobody" }
        let ordered = people.filter(\.isMe) + people.filter { !$0.isMe }
        let names = ordered.map { $0.isMe ? "me" : $0.firstName }
        return "to " + names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " +\(names.count - 3)" : "")
    }

    /// "Ana, Rui, Tomás, Clara and you": first names, in order of appearance, "you" last.
    public static func participantsText(_ people: [ConversationParticipant]) -> String {
        var seen = Set<String>()
        var names: [String] = []
        var includesMe = false
        for person in people {
            if person.isMe { includesMe = true; continue }
            if seen.insert(person.email.lowercased()).inserted { names.append(person.firstName) }
        }
        if includesMe { names.append("you") }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
    }

    /// "212 KB", "3.1 MB" (decimal units, one decimal from MB).
    public static func size(_ bytes: Int) -> String {
        if bytes < 1000 { return "\(bytes) B" }
        if bytes < 1_000_000 { return "\(Int((Double(bytes) / 1000).rounded())) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }

    /// "4 files, 3.1 MB".
    public static func attachmentSummary(_ attachments: [ConversationAttachment]) -> String {
        let total = attachments.reduce(0) { $0 + $1.byteCount }
        return "\(attachments.count) file\(attachments.count == 1 ? "" : "s"), \(size(total))"
    }

    private static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
