import Foundation
@testable import GNMime
import Testing

@Suite("GNMime calendar invite")
struct CalendarInviteTests {
    @Test func readsTheInviteOfTheFixture() throws {
        let message = try Fixtures.parse("calendar_invite.eml")
        let invite = try #require(message.calendars.first?.invite)
        #expect(invite.title == "Planning meeting")
        #expect(invite.method == "REQUEST")
        #expect(invite.organizer?.name == "Ana Beltrão")
        #expect(invite.organizer?.address.hasSuffix("example.org") == true)
        #expect(invite.start != nil)
        #expect(invite.end != nil)
        #expect(try #require(invite.end) > #require(invite.start))
    }

    @Test func parsesUTCZonedAndAllDayDates() throws {
        let text = "BEGIN:VCALENDAR\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:u1@example.com\r\nSUMMARY:Long\r\n  title\\, with comma\r\n"
            + "DTSTART:20231003T173000Z\r\nDTEND;TZID=America/Sao_Paulo:20231003T150000\r\nLOCATION:Room 1\r\n"
            + "ORGANIZER;CN=\"Ana B\":mailto:ana@example.org\r\nATTENDEE;CN=Bob:mailto:bob@example.net\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let invite = try #require(CalendarInvite(parsing: text))
        #expect(invite.uid == "u1@example.com")
        #expect(invite.title == "Long title, with comma")
        #expect(invite.start == Date(timeIntervalSince1970: 1_696_354_200))
        #expect(invite.end == Date(timeIntervalSince1970: 1_696_356_000))
        #expect(!invite.isAllDay)
        #expect(invite.location == "Room 1")
        #expect(invite.organizer == Mailbox(name: "Ana B", address: "ana@example.org"))
        #expect(invite.attendees == [Mailbox(name: "Bob", address: "bob@example.net")])

        let allDay = try #require(CalendarInvite(parsing: "BEGIN:VEVENT\nDTSTART;VALUE=DATE:20231003\nSUMMARY:Holiday\nEND:VEVENT"))
        #expect(allDay.isAllDay)
        #expect(allDay.title == "Holiday")
    }

    @Test func textWithoutAnEventIsNotAnInvite() {
        #expect(CalendarInvite(parsing: "BEGIN:VCALENDAR\nEND:VCALENDAR") == nil)
        #expect(CalendarInvite(parsing: "") == nil)
    }
}

@Suite("GNMime header editor")
struct HeaderEditorTests {
    private let mime = bytes("From: a@example.com\r\nX-Gnative-Send-At: 1\r\n 2\r\nSubject: hi\r\n\r\nX-Gnative-Send-At: body\r\n")

    @Test func readsTheUnfoldedValueOfTheFirstHeaderOnly() {
        #expect(MessageHeaderEditor.value(mime, name: "x-gnative-send-at") == "1 2")
        #expect(MessageHeaderEditor.value(mime, name: "Subject") == "hi")
        #expect(MessageHeaderEditor.value(mime, name: "Missing") == nil)
    }

    @Test func addingPrependsWhenAbsentAndKeepsWhenPresent() {
        let added = MessageHeaderEditor.adding(mime, name: MessageHeaderEditor.sendIDHeader, value: "abc")
        #expect(added.starts(with: "X-Gnative-Send-Id: abc\r\nFrom:"))
        #expect(MessageHeaderEditor.adding(mime, name: "Subject", value: "other") == mime)
    }

    @Test func removingTakesTheContinuationLinesAndOnlyTheHeaderBlock() {
        let removed = MessageHeaderEditor.removing(mime, name: MessageHeaderEditor.sendAtHeader)
        #expect(lossyUTF8(removed) == "From: a@example.com\r\nSubject: hi\r\n\r\nX-Gnative-Send-At: body\r\n")
        #expect(MessageHeaderEditor.removing(mime, name: "Missing") == mime)
    }

    @Test func settingReplaces() {
        let updated = MessageHeaderEditor.setting(mime, name: MessageHeaderEditor.sendAtHeader, value: "99")
        #expect(MessageHeaderEditor.value(updated, name: MessageHeaderEditor.sendAtHeader) == "99")
        #expect(lossyUTF8(updated).components(separatedBy: "X-Gnative-Send-At").count == 3)
    }

    @Test func worksWithLFOnlyMessages() {
        let lf = bytes("From: a@example.com\nX-Gnative-Send-Id: z\nSubject: hi\n\nbody")
        #expect(MessageHeaderEditor.value(lf, name: "X-Gnative-Send-Id") == "z")
        #expect(lossyUTF8(MessageHeaderEditor.removing(lf, name: "X-Gnative-Send-Id")) == "From: a@example.com\nSubject: hi\n\nbody")
    }

    @Test func builtMessagesCarryTheSendHeadersAfterEditing() throws {
        var message = OutgoingMessage(from: Mailbox("a@example.com"))
        message.to = [Mailbox("b@example.com")]
        message.messageID = "x@example.com"
        message.date = 1
        let built = try MessageBuilder.build(message)
        let queued = MessageHeaderEditor.setting(
            MessageHeaderEditor.setting(built.raw, name: MessageHeaderEditor.sendIDHeader, value: "id-1"),
            name: MessageHeaderEditor.sendAtHeader, value: "1700000000000"
        )
        #expect(MessageHeaderEditor.value(queued, name: MessageHeaderEditor.sendIDHeader) == "id-1")
        #expect(try MessageReader.parseRaw(queued).headers.messageID == "x@example.com")
    }
}
