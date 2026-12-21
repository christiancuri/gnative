import Foundation

/// A group of rows under a 28 px title ("Today", "Yesterday", ...).
public struct ThreadSection: Hashable, Sendable, Identifiable {
    public var title: String
    public var rows: [ThreadRow]
    public var id: String { title }
}

public enum ThreadGrouper {
    private static let titles = ["Today", "Yesterday", "Earlier this week", "Earlier"]

    /// Groups rows (already ordered) into Today, Yesterday, Earlier this week and Earlier.
    public static func sections(_ rows: [ThreadRow], now: Date, calendar: Calendar = .current, newestFirst: Bool = true) -> [ThreadSection] {
        var buckets: [String: [ThreadRow]] = [:]
        for row in rows {
            buckets[title(for: row.date, now: now, calendar: calendar), default: []].append(row)
        }
        // Fixed chronological order, whatever the first row is (a pinned old row must not lead).
        return (newestFirst ? titles : titles.reversed()).compactMap { title in buckets[title].map { ThreadSection(title: title, rows: $0) } }
    }

    public static func title(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        if let week = calendar.dateInterval(of: .weekOfYear, for: now), week.contains(date) { return "Earlier this week" }
        return "Earlier"
    }
}

/// Short date text of a list row: time today, weekday this week, otherwise "Dec 17".
public enum ThreadDateFormatter {
    public static func text(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        let format: String
        if calendar.isDate(date, inSameDayAs: now) {
            format = "HH:mm"
        } else if let week = calendar.dateInterval(of: .weekOfYear, for: now), week.contains(date) {
            format = "EEE"
        } else {
            format = "MMM d"
        }
        return formatted(date, format: format, calendar: calendar, locale: locale)
    }

    /// "Tomorrow, 08:00" style text for snoozed and scheduled rows.
    public static func futureText(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        let time = formatted(date, format: "HH:mm", calendar: calendar, locale: locale)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow \(time)"
        }
        return formatted(date, format: "MMM d", calendar: calendar, locale: locale) + " " + time
    }

    private static func formatted(_ date: Date, format: String, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

/// Counter pill text shared by the rail and the sidebar: 1...99, then "99+".
public func cappedCount(_ count: Int, cap: Int = 99) -> String? {
    if count <= 0 { return nil }
    return count > cap ? "\(cap)+" : String(count)
}
