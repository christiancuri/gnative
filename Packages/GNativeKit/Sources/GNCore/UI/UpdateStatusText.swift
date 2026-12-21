import Foundation

/// The text under "Check for Updates…" in Settings › Advanced: the running version and when Sparkle last looked.
public enum UpdateStatusText {
    public static func make(
        version: String, build: String?, lastChecked: Date?, now: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        var versionText = "Version \(version)"
        if let build, !build.isEmpty, build != version { versionText += " (\(build))" }
        return "\(versionText) · Last checked: \(checked(lastChecked, now: now, calendar: calendar, locale: locale))"
    }

    static func checked(_ date: Date?, now: Date, calendar: Calendar, locale: Locale) -> String {
        guard let date else { return "never" }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar))
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "yesterday at \(time)" }
        let day = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar))
        return "\(day) at \(time)"
    }
}
