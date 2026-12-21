import Foundation
import GNCore
import Testing

@Suite struct MailtoTests {
    private func parse(_ text: String) -> MailtoDraft? { URL(string: text).flatMap(MailtoParser.parse) }

    @Test func aPlainAddress() {
        #expect(parse("mailto:lia@example.com") == MailtoDraft(to: ["lia@example.com"]))
    }

    @Test func recipientsCcSubjectAndBody() {
        let draft = parse("mailto:a@example.com,b@example.org?cc=c@example.net&bcc=d@example.net&subject=Hello%20there&body=Line%20one%0D%0ALine%20two")
        #expect(draft?.to == ["a@example.com", "b@example.org"])
        #expect(draft?.cc == ["c@example.net"] && draft?.bcc == ["d@example.net"])
        #expect(draft?.subject == "Hello there")
        #expect(draft?.body == "Line one\nLine two")
    }

    @Test func toInTheQueryAddsToThePath() {
        #expect(parse("mailto:a@example.com?to=b@example.com")?.to == ["a@example.com", "b@example.com"])
        #expect(parse("mailto:?to=b@example.com&subject=Hi")?.to == ["b@example.com"])
    }

    @Test func percentEncodedAddressesAndPlusSigns() {
        #expect(parse("mailto:lia%40example.com")?.to == ["lia@example.com"])
        #expect(parse("mailto:a@example.com?subject=1+1")?.subject == "1+1")
    }

    @Test func aLineBreakInTheSubjectCannotAddAHeader() {
        let draft = parse("mailto:a@example.com?subject=Hi%0D%0ABcc:%20x@example.com")
        #expect(draft?.subject == "Hi Bcc: x@example.com")
        #expect(draft?.bcc.isEmpty == true)
    }

    @Test func otherSchemesAndUnknownHeadersAreIgnored() {
        #expect(parse("https://example.com") == nil)
        #expect(parse("MAILTO:a@example.com?x-custom=1")?.to == ["a@example.com"])
        #expect(parse("mailto:")?.to == [])
    }
}

@Suite struct MenuBarTextTests {
    @Test func theCounterStopsAtFifty() {
        #expect(MenuBarText.count(0) == "")
        #expect(MenuBarText.count(7) == "7")
        #expect(MenuBarText.count(50) == "50")
        #expect(MenuBarText.count(51) == "50+")
        #expect(MenuBarText.count(4_000) == "50+")
    }

    @Test func theTitleFollowsTheAppsWording() {
        #expect(MenuBarText.title(0) == "No Unread Messages")
        #expect(MenuBarText.title(1) == "1 Unread Message")
        #expect(MenuBarText.title(7) == "7 Unread Messages")
        #expect(MenuBarText.title(50) == "50 Unread Messages")
        #expect(MenuBarText.title(51) == "50+ Unread Messages")
    }

    private func arrival(_ id: String, age: TimeInterval, now: Date, code: String = "482913") -> LoginCodeArrival {
        LoginCodeArrival(
            accountID: AccountID("a"), threadID: "t-\(id)", messageID: id, sender: "Forge", kind: .code(code), receivedAt: now.addingTimeInterval(-age)
        )
    }

    @Test func recentCodesKeepFifteenMinutesNewestFirstWithoutRepeats() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var codes = RecentCodes()
        codes.record(arrival("old", age: 16 * 60, now: now))
        codes.record(arrival("a", age: 600, now: now))
        codes.record(arrival("b", age: 60, now: now))
        codes.record(arrival("a", age: 300, now: now, code: "111222"))
        let shown = codes.current(now: now)
        #expect(shown.map(\.messageID) == ["b", "a"])
        #expect(shown.last?.kind == .code("111222"))
        #expect(codes.current(now: now.addingTimeInterval(20 * 60)).isEmpty)
    }

    @Test func theMenuListsAtMostEightCodes() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var codes = RecentCodes()
        for index in 0..<12 { codes.record(arrival("m\(index)", age: TimeInterval(index), now: now)) }
        #expect(codes.current(now: now).count == 8)
    }

    @Test func aSixDigitCodeIsShownInTwoGroups() {
        let now = Date()
        #expect(arrival("x", age: 0, now: now).displayCode == "482 913")
        #expect(arrival("x", age: 0, now: now, code: "AB12").displayCode == "AB12")
    }
}

@Suite struct OnboardingFlowTests {
    @Test func theStepsRunInTheDesignedOrder() {
        #expect(OnboardingStep.allCases.map(\.title) == ["Welcome", "Google account", "Notifications", "Default mail app", "Ready"])
        var flow = OnboardingFlow()
        #expect(flow.step == .welcome)
        flow.start()
        #expect(flow.step == .account)
        flow.beginSignIn()
        #expect(flow.isWaitingForBrowser && flow.step == .account)
        flow.accountAdded(email: "lia@example.com")
        #expect(flow.step == .notifications && !flow.isWaitingForBrowser && flow.accountEmail == "lia@example.com")
        flow.completeStep()
        #expect(flow.step == .defaultMail)
        flow.completeStep()
        #expect(flow.step == .ready)
        flow.finish()
        #expect(flow.isFinished)
    }

    @Test func cancellingTheBrowserStaysOnTheAccountStep() {
        var flow = OnboardingFlow()
        flow.start()
        flow.beginSignIn()
        flow.cancelSignIn()
        #expect(flow.step == .account && !flow.isWaitingForBrowser && !flow.isFinished)
    }

    @Test func notNowSkipsTheStepsAfterTheAccountAndLeavesBeforeIt() {
        var flow = OnboardingFlow()
        flow.start()
        var without = flow
        without.skip()
        #expect(without.isFinished)
        flow.accountAdded(email: "lia@example.com")
        flow.skip()
        #expect(flow.step == .defaultMail)
        flow.skip()
        #expect(flow.step == .ready && !flow.isFinished)
    }

    @Test func theListMarksDoneCurrentAndUpcoming() {
        var flow = OnboardingFlow()
        flow.start()
        flow.accountAdded(email: "lia@example.com")
        let marks = OnboardingStep.allCases.map(flow.progress(of:))
        #expect(marks == [.done, .done, .current, .upcoming, .upcoming])
    }

    @Test func itOpensOnTheFirstRunAndWhenThereIsNoAccount() {
        #expect(OnboardingFlow.shouldShow(completedBefore: false, accountCount: 2))
        #expect(OnboardingFlow.shouldShow(completedBefore: true, accountCount: 0))
        #expect(!OnboardingFlow.shouldShow(completedBefore: true, accountCount: 1))
    }

    @Test func stepsOutOfOrderAreIgnored() {
        var flow = OnboardingFlow()
        flow.accountAdded(email: "lia@example.com")
        flow.finish()
        flow.completeStep()
        #expect(flow.step == .welcome && !flow.isFinished)
    }
}

@Suite struct AppMenuTests {
    @Test func noSetHasTwoCommandsOnOneMenuKeyOrAReservedKey() {
        for set in ShortcutSet.allCases { #expect(AppMenu.collisions(in: set).isEmpty, "\(set)") }
    }

    @Test func menuKeysComeFromTheChosenSet() {
        #expect(AppMenu.shortcut(for: .reply, in: .gnative) == KeyStroke("r", .command))
        #expect(AppMenu.shortcut(for: .nextConversation, in: .gnative) == nil)
        #expect(AppMenu.shortcut(for: .nextConversation, in: .appleMail) == KeyStroke("]", .command))
        #expect(AppMenu.shortcut(for: .archive, in: .gmail) == KeyStroke("a", [.command, .control]))
    }

    @Test func gmailSingleKeysAndChordsAreNeverMenuKeys() {
        let menuKeys = ShortcutTable.bindings(for: .gmail).compactMap { AppMenu.shortcut(for: $0.command, in: .gmail) }
        #expect(menuKeys.allSatisfy { !$0.modifiers.isEmpty })
        #expect(AppMenu.shortcut(for: .goInbox, in: .gmail) == KeyStroke("1", .command))
    }

    @Test func accountKeysExistInEverySet() {
        for set in ShortcutSet.allCases {
            for number in 1...9 { #expect(AppMenu.shortcut(for: .switchAccount(number), in: set) == KeyStroke(String(number), .control)) }
            #expect(AppMenu.shortcut(for: .showAllAccounts, in: set) == KeyStroke("0", .control))
        }
    }

    @Test func goToFolderAndTrashHaveTheirMenuKeysInEverySet() {
        for set in ShortcutSet.allCases {
            #expect(AppMenu.shortcut(for: .goToFolder, in: set) == KeyStroke("o", [.command, .shift]), "\(set)")
            #expect(AppMenu.shortcut(for: .trash, in: set) == KeyStroke("⌫", .command), "\(set)")
        }
    }

    @Test func theKeyIsShownAsTheMenuShowsIt() {
        #expect(AppMenu.display(KeyStroke("r", [.command, .shift])) == "⇧⌘R")
        #expect(AppMenu.display(KeyStroke("a", [.command, .control])) == "⌃⌘A")
    }
}

@Suite struct FocusFilterTests {
    @Test func noFilterShowsEveryAccountAndAFilterOnlyTheChosenOnes() {
        let work = AccountID("work")
        let home = AccountID("home")
        #expect(FocusFilterState().isVisible(home))
        let filtered = FocusFilterState(visibleAccounts: [work])
        #expect(filtered.isVisible(work) && !filtered.isVisible(home))
        #expect(filtered.filter([home, work]) == [work])
        #expect(filtered.allowsNotifications(for: work) && !filtered.allowsNotifications(for: home))
    }
}
