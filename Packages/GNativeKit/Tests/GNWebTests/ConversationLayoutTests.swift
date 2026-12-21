import Foundation
import GNCore
@testable import GNWeb
import Testing

@Suite("Conversation layout")
struct ConversationLayoutTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private let people = [
        ConversationParticipant(name: "Ana Bessa", email: "ana@nodo.example"),
        ConversationParticipant(name: "Rui Lobo", email: "rui@nodo.example"),
        ConversationParticipant(name: "Lia Duarte", email: "lia@nodo.example", isMe: true),
    ]

    private func messages(_ count: Int) -> [ConversationMessage] {
        (0..<count).map { index in
            ConversationMessage(
                id: "m\(index)", sender: people[index % people.count],
                date: Date(timeIntervalSince1970: 1_796_000_000 + Double(index) * 86_400), plainText: "Message \(index)"
            )
        }
    }

    @Test func shortConversationShowsEverythingAndOpensTheLast() {
        let list = messages(3)
        let entries = ConversationLayout.entries(messages: list, open: ConversationLayout.initiallyOpen(list), showEarlier: false, calendar: calendar)
        #expect(entries == [.message(id: "m0", display: .collapsed), .message(id: "m1", display: .collapsed), .message(id: "m2", display: .card)])
    }

    @Test func aTrailingReplyDraftDoesNotTakeTheOpenCard() {
        var list = messages(3)
        list[2].isDraft = true
        #expect(ConversationLayout.initiallyOpen(list) == ["m1"])
        // A conversation of drafts only still opens its last one.
        let drafts = messages(2).map { message -> ConversationMessage in
            var copy = message
            copy.isDraft = true
            return copy
        }
        #expect(ConversationLayout.initiallyOpen(drafts) == ["m1"])
    }

    @Test func fiveMessagesIsStillShort() {
        let list = messages(5)
        let entries = ConversationLayout.entries(messages: list, open: ["m4"], showEarlier: false, calendar: calendar)
        #expect(entries.count == 5)
    }

    @Test func sixMessagesFoldTheMiddle() {
        let list = messages(6)
        let entries = ConversationLayout.entries(messages: list, open: ["m5"], showEarlier: false, calendar: calendar)
        #expect(entries.count == 5)
        #expect(entries[0] == .message(id: "m0", display: .collapsed))
        guard case let .earlier(hidden, participants, range) = entries[1] else {
            Issue.record("expected the earlier row")
            return
        }
        #expect(hidden == ["m1", "m2"])
        #expect(participants == "Rui and you")
        #expect(range.contains(" to "))
        #expect(entries[2] == .message(id: "m3", display: .collapsed))
        #expect(entries[3] == .message(id: "m4", display: .collapsed))
        #expect(entries[4] == .message(id: "m5", display: .card))
    }

    @Test func twentyFourMessagesHide20() {
        let list = messages(24)
        let entries = ConversationLayout.entries(messages: list, open: ["m23"], showEarlier: false, calendar: calendar)
        guard case let .earlier(hidden, _, _) = entries[1] else {
            Issue.record("expected the earlier row")
            return
        }
        #expect(hidden.count == 20)
        #expect(entries.count == 5)
    }

    @Test func unfoldingShowsAllInPlaceAndKeepsOpenCards() {
        let list = messages(8)
        let entries = ConversationLayout.entries(messages: list, open: ["m2", "m7"], showEarlier: true, calendar: calendar)
        #expect(entries.count == 8)
        #expect(entries[2] == .message(id: "m2", display: .card))
        #expect(entries[7] == .message(id: "m7", display: .card))
        #expect(entries[3] == .message(id: "m3", display: .collapsed))
    }

    @Test func aHiddenMessageOpenedByTheUserStaysFolded() {
        // Opening happens after "Show earlier" unfolds the list, so the folded view never needs to draw it.
        let list = messages(8)
        let entries = ConversationLayout.entries(messages: list, open: ["m3", "m7"], showEarlier: false, calendar: calendar)
        #expect(entries.count == 5)
    }

    // MARK: Line

    @Test func lineIsSolidBetweenMessagesAndDashedToAnEmptyReply() {
        #expect(ConversationLayout.line(rowCount: 3, reply: .idle, isNewDraft: false) == [.solid, .solid, .dashed])
    }

    @Test func lineIsSolidWhenAReplyIsUnderWay() {
        for state in [ReplyState.inProgress, .sending, .failed, .queuedOffline] {
            #expect(ConversationLayout.line(rowCount: 2, reply: state, isNewDraft: false) == [.solid, .solid], "\(state)")
        }
    }

    @Test func aNewDraftIsDashedAllTheWay() {
        #expect(ConversationLayout.line(rowCount: 1, reply: .inProgress, isNewDraft: true) == [.dashed])
        let drafts = [ConversationMessage(id: "d", sender: people[2], date: Date(), isDraft: true)]
        #expect(ConversationLayout.isNewDraft(drafts))
        #expect(!ConversationLayout.isNewDraft(messages(2)))
        #expect(!ConversationLayout.isNewDraft([]))
    }

    @Test func noRowsNoLine() {
        #expect(ConversationLayout.line(rowCount: 0, reply: .idle, isNewDraft: false).isEmpty)
    }

    // MARK: Formatting

    @Test func datesFollowTheMockFormats() {
        let now = Date(timeIntervalSince1970: 1_797_588_000) // Fri Dec 18 2026 10:00 UTC
        let today = now.addingTimeInterval(-3_000)
        #expect(ConversationFormatting.messageDate(today, now: now, calendar: calendar) == "Today 09:10")
        #expect(ConversationFormatting.messageDate(now.addingTimeInterval(-86_400), now: now, calendar: calendar) == "Yesterday 10:00")
        #expect(ConversationFormatting.messageDate(now.addingTimeInterval(-2 * 86_400), now: now, calendar: calendar) == "Wed 10:00")
        #expect(ConversationFormatting.messageDate(now.addingTimeInterval(-16 * 86_400), now: now, calendar: calendar) == "Dec 2 10:00")
    }

    @Test func countAndRecipientsTexts() {
        let now = Date(timeIntervalSince1970: 1_797_588_000)
        let list = [
            ConversationMessage(id: "1", sender: people[0], date: now.addingTimeInterval(-86_400 * 1)),
            ConversationMessage(id: "2", sender: people[1], date: now),
        ]
        #expect(ConversationFormatting.messageCountText(list, now: now, calendar: calendar) == "2 messages since Thursday")
        #expect(ConversationFormatting.messageCountText([list[0]], now: now, calendar: calendar).isEmpty)
        #expect(ConversationFormatting.recipientSummary(to: [people[2]], cc: []) == "to me")
        #expect(ConversationFormatting.recipientSummary(to: [people[1], people[2]], cc: []) == "to me, Rui")
        #expect(ConversationFormatting.size(212_000) == "212 KB")
        #expect(ConversationFormatting.size(3_100_000) == "3.1 MB")
    }

    @Test func replyTargetSkipsMyOwnMessages() {
        let content = ConversationContent(
            key: ThreadKey(accountID: AccountID("a"), threadID: "t"), subject: "s", accountName: "Nodo",
            messages: [
                ConversationMessage(id: "1", sender: people[0], to: [people[2]], date: Date()),
                ConversationMessage(id: "2", sender: people[2], to: [people[0], people[1]], date: Date()),
            ]
        )
        #expect(content.replyTarget?.firstName == "Ana")
        #expect(content.replyAllNames == ["Ana Bessa", "Rui Lobo"])
    }
}
