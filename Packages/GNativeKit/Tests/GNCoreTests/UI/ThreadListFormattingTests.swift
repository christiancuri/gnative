import Foundation
@testable import GNCore
import Testing

@Suite("Thread list formatting")
struct ThreadListFormattingTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 9, _ minute: Int = 12, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func row(_ id: String, _ date: Date) -> ThreadRow {
        ThreadRow(key: ThreadKey(accountID: AccountID("a"), threadID: id), senderName: "X", subject: "S", date: date)
    }

    @Test func groupsByDay() {
        // Dec 20 2026 is a Sunday; the week starts Monday Dec 14.
        let now = date(20, 12, 0)
        let rows = [row("1", date(20)), row("2", date(19)), row("3", date(16)), row("4", date(10))]
        let sections = ThreadGrouper.sections(rows, now: now, calendar: calendar)
        #expect(sections.map(\.title) == ["Today", "Yesterday", "Earlier this week", "Earlier"])
        #expect(sections.map { $0.rows.count } == [1, 1, 1, 1])
    }

    @Test func sectionsStayChronologicalWithAPinnedOldRowFirst() {
        let now = date(20, 12, 0)
        let rows = [row("old", date(10)), row("new", date(20))]
        let sections = ThreadGrouper.sections(rows, now: now, calendar: calendar)
        #expect(sections.map(\.title) == ["Today", "Earlier"])
    }

    @Test func oldestFirstReversesTheSections() {
        let now = date(20, 12, 0)
        let rows = [row("old", date(10)), row("new", date(20))]
        let sections = ThreadGrouper.sections(rows, now: now, calendar: calendar, newestFirst: false)
        #expect(sections.map(\.title) == ["Earlier", "Today"])
    }

    @Test func rowDateText() {
        let now = date(20, 12, 0)
        #expect(ThreadDateFormatter.text(for: date(20, 9, 12), now: now, calendar: calendar) == "09:12")
        #expect(ThreadDateFormatter.text(for: date(18), now: now, calendar: calendar) == "Fri")
        #expect(ThreadDateFormatter.text(for: date(10), now: now, calendar: calendar) == "Dec 10")
        #expect(ThreadDateFormatter.futureText(for: date(21, 8, 0), now: now, calendar: calendar) == "Tomorrow 08:00")
    }

    @Test func cappedCounts() {
        #expect(cappedCount(0) == nil)
        #expect(cappedCount(5) == "5")
        #expect(cappedCount(99) == "99")
        #expect(cappedCount(100) == "99+")
    }
}
