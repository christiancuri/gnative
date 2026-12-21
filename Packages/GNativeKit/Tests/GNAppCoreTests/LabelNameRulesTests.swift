import GNAppCore
import Testing

struct LabelNameRulesTests {
    private let existing = ["Work", "Work/Reports", "Receipts"]

    @Test func acceptsAndTrimsAValidName() throws {
        #expect(try LabelNameRules.validate("  Travel  ", existing: existing) == "Travel")
        #expect(try LabelNameRules.validate("Reports", existing: existing) == "Reports")
    }

    @Test func refusesEmptyLongReservedAndDuplicateNames() {
        #expect(throws: LabelNameError.empty) { try LabelNameRules.validate("   ", existing: existing) }
        #expect(throws: LabelNameError.tooLong) { try LabelNameRules.validate(String(repeating: "a", count: 226), existing: existing) }
        #expect(throws: LabelNameError.reserved) { try LabelNameRules.validate("Inbox", existing: existing) }
        #expect(throws: LabelNameError.alreadyExists) { try LabelNameRules.validate("receipts", existing: existing) }
        #expect(throws: LabelNameError.invalidCharacters) { try LabelNameRules.validate("/Work", existing: existing) }
    }

    @Test func renamingAParentRenamesItsChildren() throws {
        let labels = [(id: "1", name: "Work"), (id: "2", name: "Work/Reports"), (id: "3", name: "Work/Reports/Q4"), (id: "4", name: "Workshop")]
        let plan = try LabelNameRules.renamePlan(labels: labels, id: "1", to: "Office")
        #expect(plan.map(\.id) == ["1", "2", "3"])
        #expect(plan.map(\.name) == ["Office", "Office/Reports", "Office/Reports/Q4"])
        let nested = try LabelNameRules.renamePlan(labels: labels, id: "2", to: "Docs")
        #expect(nested.map(\.name) == ["Work/Docs", "Work/Docs/Q4"])
    }

    @Test func renamingIntoALabelThatStaysIsRefused() {
        let labels = [(id: "1", name: "Work"), (id: "2", name: "Work/Reports"), (id: "3", name: "Office/Reports")]
        #expect(throws: LabelNameError.alreadyExists) { try LabelNameRules.renamePlan(labels: labels, id: "1", to: "Office") }
    }

    @Test func renamingKeepsItsOwnNameAllowedAndNestsUnderAParent() throws {
        #expect(try LabelNameRules.validate("Receipts", existing: existing, ignoring: "Receipts") == "Receipts")
        #expect(LabelNameRules.fullName("Q4", parent: "Work/Reports") == "Work/Reports/Q4")
        #expect(LabelNameRules.fullName("Q4", parent: nil) == "Q4")
    }
}
