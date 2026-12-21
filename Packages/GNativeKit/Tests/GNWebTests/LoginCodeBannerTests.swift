import Foundation
@testable import GNWeb
import Testing

@Suite("Login code banner")
struct LoginCodeBannerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let sender = ConversationParticipant(name: "Acme Accounts", email: "no-reply@accounts.acme.example")
    private let me = ConversationParticipant(name: "Lia", email: "lia@example.test", isMe: true)

    private func message(
        _ id: String, minutesAgo: Double, code: String? = nil, link: URL? = nil, draft: Bool = false, from: ConversationParticipant? = nil
    ) -> ConversationMessage {
        ConversationMessage(
            id: id, sender: from ?? sender, date: now.addingTimeInterval(-minutesAgo * 60), isDraft: draft, loginCode: code, loginLink: link
        )
    }

    @Test func theNewestMessageWithACodeWins() {
        let messages = [
            message("a", minutesAgo: 30, code: "111111"),
            message("b", minutesAgo: 12, code: "222222"),
            message("c", minutesAgo: 2, code: "333333"),
            message("d", minutesAgo: 1),
        ]
        let banner = LoginCodeBanner.latest(in: messages)
        #expect(banner?.kind == .code("333333"))
        #expect(banner?.messageID == "c")
    }

    @Test func theOrderOfTheMessagesDoesNotMatter() {
        let messages = [message("c", minutesAgo: 2, code: "333333"), message("a", minutesAgo: 30, code: "111111")]
        #expect(LoginCodeBanner.latest(in: messages)?.kind == .code("333333"))
    }

    @Test func draftsAndOwnMessagesDoNotCount() {
        let messages = [
            message("a", minutesAgo: 30, code: "111111"),
            message("d", minutesAgo: 1, code: "999999", draft: true),
            message("m", minutesAgo: 1, code: "888888", from: me),
        ]
        #expect(LoginCodeBanner.latest(in: messages)?.messageID == "a")
        #expect(LoginCodeBanner.latest(in: [message("x", minutesAgo: 1)]) == nil)
    }

    @Test func aLinkShowsWhenTheMessageHasNoCode() throws {
        let url = try #require(URL(string: "https://app.example.test/auth/magic?token=abc"))
        let banner = LoginCodeBanner.latest(in: [message("a", minutesAgo: 1, link: url)])
        #expect(banner?.kind == .link(url))
    }

    @Test func relativeTextAndExpiry() {
        #expect(LoginCodeBanner.relativeText(age: 5) == "just now")
        #expect(LoginCodeBanner.relativeText(age: 120) == "2 min ago")
        #expect(LoginCodeBanner.relativeText(age: 3599) == "59 min ago")
        #expect(LoginCodeBanner.relativeText(age: 3600) == "1 hr ago")
        #expect(LoginCodeBanner.relativeText(age: 3 * 3600) == "3 hr ago")
        #expect(LoginCodeBanner.relativeText(age: 86400) == "1 day ago")
        #expect(LoginCodeBanner.relativeText(age: 3 * 86400) == "3 days ago")
        let fresh = LoginCodeBanner(kind: .code("123456"), messageID: "a", receivedAt: now.addingTimeInterval(-14 * 60), senderName: "x")
        let old = LoginCodeBanner(kind: .code("123456"), messageID: "a", receivedAt: now.addingTimeInterval(-16 * 60), senderName: "x")
        #expect(!fresh.isLikelyExpired(now: now))
        #expect(old.isLikelyExpired(now: now))
        #expect(fresh.caption(now: now) == "from the latest email · 14 min ago")
    }

    @Test func aFutureDateCountsAsJustNow() {
        let banner = LoginCodeBanner(kind: .code("123456"), messageID: "a", receivedAt: now.addingTimeInterval(60), senderName: "x")
        #expect(banner.caption(now: now) == "from the latest email · just now")
    }

    @Test func groupsAndAccessibilityLabel() {
        #expect(LoginCodeBanner.groups(of: "811523").map { String($0) } == ["811", "523"])
        #expect(LoginCodeBanner.groups(of: "12345678").map { String($0) } == ["1234", "5678"])
        #expect(LoginCodeBanner.groups(of: "5A3F9C1").map { String($0) } == ["5A3F9C1"])
        #expect(LoginCodeBanner.groups(of: "4821").map { String($0) } == ["4821"])
        #expect(LoginCodeBanner.accessibilityLabel(code: "811523") == "Login code 8 1 1 5 2 3")
    }
}
