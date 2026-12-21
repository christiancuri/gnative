import Foundation
@testable import GNCore
import Testing

@Suite("GNCore sync waiting text") struct SyncWaitingTextTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func countsDownAndFallsBackWhenTheTimeIsUp() {
        #expect(SyncWaitingText.make(until: now.addingTimeInterval(12), now: now) == "Gmail limit reached — retrying in 12s")
        #expect(SyncWaitingText.make(until: now.addingTimeInterval(0.2), now: now) == "Gmail limit reached — retrying in 1s")
        #expect(SyncWaitingText.make(until: now.addingTimeInterval(-3), now: now) == "Waiting for Gmail…")
    }
}

@Suite("GNCore update status text") struct UpdateStatusTextTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let locale = Locale(identifier: "en_US")

    private func text(_ last: Date?, build: String? = "12") -> String {
        UpdateStatusText.make(version: "0.4.0", build: build, lastChecked: last, now: now, calendar: calendar, locale: locale)
    }

    @Test func neverCheckedSaysSo() {
        #expect(text(nil) == "Version 0.4.0 (12) · Last checked: never")
    }

    @Test func todayAndYesterdayAreNamed() {
        #expect(text(now.addingTimeInterval(-60)).contains("Last checked: today at"))
        #expect(text(now.addingTimeInterval(-86_400)).contains("Last checked: yesterday at"))
    }

    @Test func olderChecksShowTheDateAndTheBuildIsOptional() {
        let old = text(now.addingTimeInterval(-5 * 86_400), build: nil)
        #expect(old.hasPrefix("Version 0.4.0 · Last checked: ") && !old.contains("today") && !old.contains("yesterday"))
        #expect(text(nil, build: "0.4.0").hasPrefix("Version 0.4.0 · "))
    }
}
