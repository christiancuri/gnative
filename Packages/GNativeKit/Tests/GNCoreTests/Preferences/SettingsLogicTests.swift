import Foundation
@testable import GNCore
import Testing

@Suite("Settings logic")
struct SettingsLogicTests {
    @Test func hexIsNormalizedOrRejected() {
        #expect(HexColor.normalize("#3fa7d6") == "#3FA7D6")
        #expect(HexColor.normalize("3FA7D6") == "#3FA7D6")
        #expect(HexColor.normalize(" #3fa ") == "#33FFAA")
        for bad in ["", "#", "#12", "#12345", "#1234567", "zzzzzz", "#12 456", "#ÅÅÅÅÅÅ"] {
            #expect(HexColor.normalize(bad) == nil, Comment(rawValue: bad))
        }
        #expect(HexColor.isValid("#000000") && !HexColor.isValid("#00000g"))
    }

    @Test func hueRoundTripsThroughTheStrip() throws {
        #expect(HexColor.fromHue(0) == HexColor.fromHue(360))
        for degrees in stride(from: 0.0, to: 360.0, by: 20) {
            let hex = HexColor.fromHue(degrees)
            #expect(HexColor.isValid(hex))
            let back = try #require(HexColor.hue(of: hex))
            let gap = min(abs(back - degrees), 360 - abs(back - degrees))
            #expect(gap < 1.5, Comment(rawValue: "\(degrees) -> \(hex) -> \(back)"))
        }
        #expect(HexColor.hue(of: "#808080") == 0)
        #expect(HexColor.hue(of: "nope") == nil)
    }

    @Test func byteTextAndShares() {
        #expect(ByteText.short(900_000_000) == "900 MB")
        #expect(ByteText.short(1_800_000_000) == "1.8 GB")
        #expect(ByteText.short(2_000) == "2 KB")
        #expect(ByteText.short(12) == "12 B")
        #expect(ByteText.short(-5) == "0 B")
        let shares = ByteText.shares([900, 700, 200])
        #expect(shares.reduce(0, +) > 0.999 && shares[0] == 0.5)
        #expect(ByteText.shares([0, 0]) == [0, 0])
    }

    private var sentry: FilterDraft {
        var draft = FilterDraft()
        draft.from = "sentry.io"
        draft.hasWords = "TokenExpiredError"
        draft.skipInbox = true
        draft.applyLabel = true
        draft.labelID = "Label_1"
        draft.labelName = "Incidents"
        return draft
    }

    @Test func summarySentenceFollowsTheFields() {
        #expect(sentry.summary == "Mail from sentry.io with “TokenExpiredError” skips the Inbox and gets Incidents.")
        #expect(sentry.queryLine == "from:sentry.io TokenExpiredError")
        #expect(sentry.actionsLine == "Skip the Inbox, apply Incidents")

        var invoice = FilterDraft()
        invoice.subject = "invoice"
        invoice.markRead = true
        invoice.applyLabel = true
        invoice.labelName = "Invoices"
        invoice.labelID = "Label_2"
        #expect(invoice.queryLine == "subject:invoice")
        #expect(invoice.actionsLine == "Mark as read, apply Invoices")
        #expect(invoice.summary == "Mail with the subject “invoice” is marked as read and gets Invoices.")

        var everything = FilterDraft()
        everything.to = "me@example.com"
        everything.doesntHave = "unsubscribe"
        everything.hasAttachment = true
        everything.star = true
        everything.forwardEnabled = true
        everything.forwardTo = "a@example.org"
        everything.moveToTrash = true
        #expect(
            everything.summary
                == "Mail to me@example.com without “unsubscribe” that has an attachment gets a star, is forwarded to a@example.org and goes to the Trash."
        )
        #expect(everything.queryLine == "to:me@example.com -unsubscribe has:attachment")
    }

    @Test func summaryWithoutCriteriaOrActions() {
        #expect(FilterDraft().summary == "Every message does nothing yet.")
        var draft = FilterDraft()
        draft.from = "a@example.com"
        #expect(draft.summary == "Mail from a@example.com does nothing yet.")
        #expect(draft.actionsLine == "No actions")
        // A label switched on without a label name adds nothing to the sentence.
        draft.applyLabel = true
        #expect(draft.summary == "Mail from a@example.com does nothing yet.")
    }

    @Test func validation() {
        #expect(sentry.isValid)
        #expect(FilterDraft().problem == "Add at least one thing to match.")
        var noAction = FilterDraft()
        noAction.from = "a@example.com"
        #expect(noAction.problem == "Choose at least one action.")
        var noLabel = noAction
        noLabel.applyLabel = true
        #expect(noLabel.problem == "Choose a label to apply.")
        var forward = noAction
        forward.forwardEnabled = true
        forward.forwardTo = "not an address"
        #expect(forward.problem == "Forward to needs an address.")
        forward.forwardTo = "ok@example.org"
        #expect(forward.isValid)
        // Whitespace alone is not a criterion.
        var blank = FilterDraft()
        blank.from = "   "
        blank.star = true
        #expect(blank.problem == "Add at least one thing to match.")
    }

    @MainActor
    @Test func newPreferenceFieldsRoundTripAndDefault() throws {
        let suite = "gn.test.settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        #expect(!store.app.appearance.keepSidebarDark && store.app.reading.showTrackerCount && store.app.reading.showSenderLogos)
        #expect(!store.app.general.hideDockIcon && !store.app.general.clearClipboardAfterCode)
        store.app.appearance.keepSidebarDark = true
        store.app.reading.showSenderLogos = false
        store.app.general.hideDockIcon = true
        let again = PreferencesStore(defaults: defaults)
        #expect(again.app.appearance.keepSidebarDark && !again.app.reading.showSenderLogos && again.app.general.hideDockIcon)
        // A panel stored before these fields existed still loads with their defaults.
        defaults.set(Data(#"{"theme":"dark"}"#.utf8), forKey: PreferencesStorage.prefix + "panel.appearance")
        let old = PreferencesStore(defaults: defaults).app.appearance
        #expect(old.theme == .dark && !old.keepSidebarDark)
    }
}
