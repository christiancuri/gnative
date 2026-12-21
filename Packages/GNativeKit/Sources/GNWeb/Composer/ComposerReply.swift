import Foundation
import GNCore

/// Recipients, subject and quote of replies and forwards. Pure functions.
public enum ComposerReply {
    /// To and Cc of a reply. `me` is every address of the account (lower case): the user never writes to themselves, and
    /// answering one's own message goes to the people it was sent to.
    public static func recipients(mode: ComposerMode, source: ReplySource, me: Set<String>) -> (to: [EmailAddress], cc: [EmailAddress]) {
        guard mode.isReply else { return ([], []) }
        func isMe(_ address: EmailAddress) -> Bool { me.contains(address.email.lowercased()) }
        let origin = source.replyTo ?? source.sender
        var to: [EmailAddress] = isMe(source.sender) ? source.to.filter { !isMe($0) } : [origin]
        if to.isEmpty { to = [origin] }
        guard mode == .replyAll else { return (unique(to), []) }
        let taken = Set(to.map(\.id))
        let cc = unique((source.to + source.cc).filter { !isMe($0) && !taken.contains($0.id) })
        return (unique(to), cc)
    }

    private static func unique(_ list: [EmailAddress]) -> [EmailAddress] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    /// "Re: x" / "Fwd: x"; an existing prefix is not doubled.
    public static func subject(mode: ComposerMode, original: String) -> String {
        let trimmed = original.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .new:
            return trimmed
        case .reply, .replyAll:
            return hasPrefix(trimmed, ["re:"]) ? trimmed : "Re: \(trimmed)"
        case .forward:
            return hasPrefix(trimmed, ["fwd:", "fw:"]) ? trimmed : "Fwd: \(trimmed)"
        }
    }

    private static func hasPrefix(_ text: String, _ prefixes: [String]) -> Bool {
        let lower = text.lowercased()
        return prefixes.contains { lower.hasPrefix($0) }
    }

    /// The editor HTML of the quoted message: an empty first line, then the `gmail_quote` block (the editor and the
    /// serializer already know this shape).
    public static func quoteHTML(mode: ComposerMode, source: ReplySource, calendar: Calendar) -> String {
        guard mode != .new else { return "" }
        let content = source.html ?? "<div>\(escape(source.plainText).replacingOccurrences(of: "\n", with: "<br>"))</div>"
        let date = formatted(source.date, calendar: calendar)
        if mode == .forward {
            let headers = [
                "From: \(escape(source.sender.formatted))",
                "Date: \(date)",
                "Subject: \(escape(source.subject))",
                "To: \(escape(source.to.map(\.formatted).joined(separator: ", ")))",
            ].joined(separator: "<br>")
            return """
            <div><br></div><div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">\
            ---------- Forwarded message ---------<br>\(headers)<br></div><br>\(content)</div>
            """
        }
        let attribution = "On \(date), \(escape(source.sender.formatted)) wrote:"
        return """
        <div><br></div><div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">\(attribution)<br></div>\
        <blockquote class="gmail_quote">\(content)</blockquote></div>
        """
    }

    public static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func formatted(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d 'at' HH:mm"
        return formatter.string(from: date)
    }
}

/// `{{ name }}` variables of templates, with `{{ name | default }}` (the Mimestream syntax the legacy app read).
public enum ComposerTemplates {
    public struct Context: Sendable {
        public var recipient: EmailAddress?
        public var from: EmailAddress?
        public var parentSubject: String?
        public var now: Date
        public var calendar: Calendar
        public var custom: [String: String]

        public init(
            recipient: EmailAddress? = nil, from: EmailAddress? = nil, parentSubject: String? = nil, now: Date,
            calendar: Calendar, custom: [String: String] = [:]
        ) {
            self.recipient = recipient
            self.from = from
            self.parentSubject = parentSubject
            self.now = now
            self.calendar = calendar
            self.custom = custom
        }
    }

    /// Replaces the variables; unknown ones stay as written, known ones without a value become their default (or nothing).
    public static func expand(_ text: String, context: Context, html: Bool = false) -> String {
        guard text.contains("{{"),
              let expression = try? NSRegularExpression(pattern: #"\{\{\s*([A-Za-z_.]+)\s*(?:\|\s*([^}]*?))?\s*\}\}"#) else { return text }
        return HTMLAttributes.replace(expression, in: text) { match in
            guard let found = expression.firstMatch(in: match, range: NSRange(match.startIndex..., in: match)),
                  let nameRange = Range(found.range(at: 1), in: match) else { return nil }
            let name = String(match[nameRange])
            let fallback = Range(found.range(at: 2), in: match).map { String(match[$0]) } ?? ""
            guard let known = value(of: name, context: context) else { return nil }
            let result = known.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
            return html ? ComposerReply.escape(result) : result
        }
    }

    /// `nil`: not a variable. `.some(nil)`: a variable with no value now.
    private static func value(of name: String, context: Context) -> String?? {
        func person(_ address: EmailAddress?, _ field: String) -> String?? {
            switch field {
            case "first_name": .some(address?.firstName)
            case "last_name": .some(address?.lastName)
            case "full_name": .some(address?.displayName)
            case "email_address": .some(address?.email)
            default: nil
            }
        }
        if name.hasPrefix("recipient.") { return person(context.recipient, String(name.dropFirst(10))) }
        if name.hasPrefix("from.") { return person(context.from, String(name.dropFirst(5))) }
        if name == "parent_message.subject" { return .some(context.parentSubject) }
        if name.hasPrefix("custom.") { return .some(context.custom[String(name.dropFirst(7))]) }
        if name.hasPrefix("now.") {
            let style: (String, String)? = switch name {
            case "now.date_long": ("MMMM d, yyyy", "")
            case "now.date_medium": ("MMM d, yyyy", "")
            case "now.date_short": ("M/d/yy", "")
            case "now.time_short": ("HH:mm", "")
            case "now.time_medium": ("HH:mm:ss", "")
            default: nil
            }
            guard let style else { return nil }
            let formatter = DateFormatter()
            formatter.calendar = context.calendar
            formatter.timeZone = context.calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = style.0
            return .some(formatter.string(from: context.now))
        }
        return nil
    }
}

/// A preset of "Send Later".
public struct SendLaterPreset: Hashable, Sendable, Identifiable {
    public var title: String
    public var date: Date
    public var id: String { title }

    /// Tomorrow morning (08:00), tomorrow afternoon (13:00) and the next Monday morning (08:00); presets already past
    /// or closer than a minute are dropped, and Monday is not offered when it is tomorrow.
    public static func presets(now: Date, calendar: Calendar) -> [SendLaterPreset] {
        let start = calendar.startOfDay(for: now)
        func at(_ day: Date, _ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        var result = [
            SendLaterPreset(title: "Tomorrow morning", date: at(tomorrow, 8)),
            SendLaterPreset(title: "Tomorrow afternoon", date: at(tomorrow, 13)),
        ]
        let monday = calendar.nextDate(after: now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime) ?? tomorrow
        if !calendar.isDate(monday, inSameDayAs: tomorrow) {
            result.append(SendLaterPreset(title: "Monday morning", date: at(monday, 8)))
        }
        return result.filter { $0.date.timeIntervalSince(now) >= 60 }
    }
}
