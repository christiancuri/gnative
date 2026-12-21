import GNAppCore
import GNCore
import GNGmail
import Testing

@Suite struct FilterMappingTests {
    private let labels = ["Label_1": "Incidents"]

    @Test func aGmailFilterBecomesTheEditorsFields() {
        let filter = GmailFilter(
            id: "f1",
            criteria: FilterCriteria(from: "sentry.io", query: "TokenExpiredError"),
            action: FilterAction(addLabelIds: ["Label_1"], removeLabelIds: ["INBOX"])
        )
        let draft = FilterMapping.draft(from: filter, labels: labels)
        #expect(draft.from == "sentry.io" && draft.hasWords == "TokenExpiredError")
        #expect(draft.skipInbox && !draft.markRead && !draft.star && !draft.moveToTrash)
        #expect(draft.applyLabel && draft.labelID == "Label_1" && draft.labelName == "Incidents")
        #expect(draft.summary == "Mail from sentry.io with “TokenExpiredError” skips the Inbox and gets Incidents.")
    }

    @Test func theEditorsFieldsBecomeAGmailFilter() {
        var draft = FilterDraft()
        draft.from = " a@example.com "
        draft.hasAttachment = true
        draft.markRead = true
        draft.star = true
        draft.moveToTrash = true
        draft.forwardEnabled = true
        draft.forwardTo = "b@example.org"
        let filter = FilterMapping.gmail(from: draft)
        #expect(filter.criteria?.from == "a@example.com" && filter.criteria?.to == nil && filter.criteria?.hasAttachment == true)
        #expect(filter.action?.removeLabelIds == ["UNREAD"])
        #expect(filter.action?.addLabelIds == ["STARRED", "TRASH"])
        #expect(filter.action?.forward == "b@example.org")
    }

    @Test func roundTripKeepsEveryField() {
        var draft = FilterDraft()
        draft.from = "a@example.com"
        draft.to = "me@example.com"
        draft.subject = "Invoice"
        draft.hasWords = "paid"
        draft.doesntHave = "spam"
        draft.hasAttachment = true
        draft.skipInbox = true
        draft.markRead = true
        draft.applyLabel = true
        draft.labelID = "Label_1"
        draft.labelName = "Incidents"
        let back = FilterMapping.draft(from: FilterMapping.gmail(from: draft), labels: labels)
        #expect(back == draft)
    }

    @Test func aLabelOfAnotherAccountOrASystemLabelIsNotTheAppliedLabel() {
        let filter = GmailFilter(id: "f", criteria: FilterCriteria(from: "x"), action: FilterAction(addLabelIds: ["Label_9", "IMPORTANT"]))
        let draft = FilterMapping.draft(from: filter, labels: labels)
        #expect(!draft.applyLabel && draft.labelID == nil)
    }
}
