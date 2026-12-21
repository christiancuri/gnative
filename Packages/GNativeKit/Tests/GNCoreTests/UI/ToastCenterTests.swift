import Foundation
@testable import GNCore
import Testing

@MainActor
@Suite("ToastCenter")
struct ToastCenterTests {
    @Test func durationsFollowTheDesign() {
        #expect(ToastRequest.archived("Hello", account: nil).duration == 6)
        #expect(ToastRequest.archived("Hello", account: nil).message == "Archived “Hello”")
        #expect(ToastRequest.sent(account: nil).duration == 3)
        #expect(ToastRequest.sending(seconds: 5, account: nil).message == "Sending in 5 s")
    }

    @Test func oneToastAtATimeAndActionRuns() {
        let center = ToastCenter()
        var undone = false
        center.show(.archived("One", account: nil)) { undone = true }
        let second = ToastRequest.sent(account: nil)
        center.show(second)
        #expect(center.current?.id == second.id)
        center.performAction()
        #expect(center.current == nil)
        #expect(undone == false)

        center.show(.archived("Two", account: nil)) { undone = true }
        center.performAction()
        #expect(undone)
        #expect(center.current == nil)
    }

    @Test func dismissesAfterItsDuration() async throws {
        let center = ToastCenter()
        center.show(ToastRequest(kind: .info, message: "Quick", duration: 0.2))
        #expect(center.current != nil)
        try await Task.sleep(for: .milliseconds(600))
        #expect(center.current == nil)
    }
}
