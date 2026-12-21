import GNAppCore
import GNCore
import Testing

struct FilterDraftMessageTests {
    @Test func takesTheSenderAndTheSubjectWithoutReplyPrefixes() {
        let draft = FilterDraft.matching(senderEmail: " dana@example.test ", subject: "Re: RE: Fwd: Weekly \"report\"")
        #expect(draft.from == "dana@example.test")
        #expect(draft.subject == "Weekly report")
        #expect(draft.hasCriteria)
        #expect(!draft.hasActions)
    }

    @Test func missingValuesGiveAnEmptyCriterion() {
        let draft = FilterDraft.matching(senderEmail: nil, subject: nil)
        #expect(!draft.hasCriteria)
    }
}
