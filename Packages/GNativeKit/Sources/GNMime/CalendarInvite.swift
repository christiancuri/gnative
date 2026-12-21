import Foundation

/// The basic fields of an iCalendar invite: title, when, organizer (RFC 5545, first `VEVENT` only).
public struct CalendarInvite: Equatable, Sendable {
    public var method: String?
    public var uid: String?
    public var title: String?
    public var start: Date?
    public var end: Date?
    /// `VALUE=DATE`: the event has no time of day.
    public var isAllDay = false
    public var location: String?
    public var details: String?
    public var organizer: Mailbox?
    public var attendees: [Mailbox] = []

    /// nil when the text has no `VEVENT`.
    public init?(parsing text: String) {
        let lines = Self.unfold(text)
        var inEvent = false
        var sawEvent = false
        for line in lines {
            let upper = line.uppercased()
            if upper == "BEGIN:VEVENT" {
                if sawEvent { break }
                inEvent = true
                sawEvent = true
                continue
            }
            if upper == "END:VEVENT" { inEvent = false; continue }
            guard let property = Self.property(line) else { continue }
            if property.name == "METHOD", !inEvent { method = property.value.uppercased(); continue }
            guard inEvent else { continue }
            apply(property)
        }
        if !sawEvent { return nil }
    }

    private mutating func apply(_ property: Property) {
        switch property.name {
        case "UID": uid = property.value
        case "SUMMARY": title = Self.unescape(property.value)
        case "LOCATION": location = Self.unescape(property.value)
        case "DESCRIPTION": details = Self.unescape(property.value)
        case "DTSTART":
            let parsed = Self.date(property)
            start = parsed.date
            isAllDay = parsed.allDay
        case "DTEND": end = Self.date(property).date
        case "ORGANIZER": organizer = Self.mailbox(property)
        case "ATTENDEE": if let attendee = Self.mailbox(property) { attendees.append(attendee) }
        default: break
        }
    }

    struct Property {
        var name: String
        var params: [String: String]
        var value: String
    }

    /// Joins continuation lines (a line starting with space or tab continues the previous one).
    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            if raw.first == " " || raw.first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else {
                lines.append(String(raw))
            }
        }
        return lines
    }

    static func property(_ line: String) -> Property? {
        var quoted = false
        var colon: String.Index?
        for index in line.indices {
            let char = line[index]
            if char == "\"" { quoted.toggle() }
            if char == ":", !quoted { colon = index; break }
        }
        guard let colon else { return nil }
        let head = HeaderCodec.splitTopLevel(String(line[..<colon]), separator: ";")
        guard let name = head.first?.uppercased(), !name.isEmpty else { return nil }
        var params: [String: String] = [:]
        for piece in head.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            let key = piece[..<equals].uppercased()
            let value = piece[piece.index(after: equals)...].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            params[key] = value
        }
        return Property(name: name, params: params, value: String(line[line.index(after: colon)...]))
    }

    static func unescape(_ text: String) -> String {
        var out = ""
        var escaped = false
        for char in text {
            if escaped {
                out.append(char == "n" || char == "N" ? "\n" : char)
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else {
                out.append(char)
            }
        }
        return out
    }

    static func date(_ property: Property) -> (date: Date?, allDay: Bool) {
        let value = property.value.trimmingCharacters(in: .whitespaces)
        let digits = value.filter { $0.isNumber || $0 == "T" || $0 == "Z" }
        let allDay = property.params["VALUE"]?.uppercased() == "DATE" || (digits.count == 8)
        var zone = TimeZone(secondsFromGMT: 0) ?? .current
        if !allDay, !value.hasSuffix("Z") {
            // A floating time or a TZID: the TZID wins; floating falls back to the device zone.
            zone = property.params["TZID"].flatMap(TimeZone.init(identifier:)) ?? .current
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var components = DateComponents()
        let numbers = digits.filter(\.isNumber)
        guard numbers.count >= 8, let year = Int(numbers.prefix(4)), let month = Int(numbers.dropFirst(4).prefix(2)),
              let day = Int(numbers.dropFirst(6).prefix(2)) else { return (nil, allDay) }
        components.year = year
        components.month = month
        components.day = day
        if !allDay, numbers.count >= 12 {
            components.hour = Int(numbers.dropFirst(8).prefix(2))
            components.minute = Int(numbers.dropFirst(10).prefix(2))
            components.second = numbers.count >= 14 ? Int(numbers.dropFirst(12).prefix(2)) : 0
        }
        return (calendar.date(from: components), allDay)
    }

    static func mailbox(_ property: Property) -> Mailbox? {
        var address = property.value.trimmingCharacters(in: .whitespaces)
        if address.lowercased().hasPrefix("mailto:") { address = String(address.dropFirst(7)) }
        guard address.contains("@") else { return nil }
        return Mailbox(name: property.params["CN"] ?? "", address: address)
    }
}
