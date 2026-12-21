import Foundation
import GNAppCore
import GNCore
import GNStore
import Testing

import Synchronization

private final class LoginBox: Sendable {
    private let items = Mutex<[LoginCodeArrival]>([])
    var all: [LoginCodeArrival] { items.withLock { $0 } }
    func append(_ arrival: LoginCodeArrival) { items.withLock { $0.append(arrival) } }
}

@Suite(.serialized) struct SettingsServicesTests {
    private func draft(from: String, label: String? = nil) -> FilterDraft {
        var draft = FilterDraft()
        draft.from = from
        draft.skipInbox = true
        if let label {
            draft.applyLabel = true
            draft.labelID = label
        }
        return draft
    }

    @Test func userLabelsAreOfferedWithoutTheSystemOnes() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        let labels = try await harness.services.settingsLabels(for: account.id)
        #expect(labels == [SettingsLabel(id: "Label_1", name: "Projects")])
    }

    @Test func savingAFilterCreatesItAndListingReadsItBack() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        #expect(try await harness.services.filters(for: account.id).isEmpty)
        let saved = try await harness.services.saveFilter(draft(from: "sentry.io", label: "Label_1"), replacing: nil, for: account.id)
        let listed = try await harness.services.filters(for: account.id)
        #expect(listed.map(\.id) == [saved.id])
        #expect(listed.first?.draft.from == "sentry.io")
        #expect(listed.first?.draft.skipInbox == true)
        #expect(listed.first?.draft.labelName == "Projects")
    }

    @Test func editingAFilterCreatesTheNewOneAndDeletesTheOld() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        let first = try await harness.services.saveFilter(draft(from: "a.example"), replacing: nil, for: account.id)
        let second = try await harness.services.saveFilter(draft(from: "b.example"), replacing: first.id, for: account.id)
        #expect(second.id != first.id)
        let listed = try await harness.services.filters(for: account.id)
        #expect(listed.map(\.id) == [second.id])
        #expect(listed.first?.draft.from == "b.example")
    }

    @Test func aFailedDeleteKeepsTheOldFilterWhenEditing() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        let first = try await harness.services.saveFilter(draft(from: "a.example"), replacing: nil, for: account.id)
        harness.gmail("alice@example.test").failNext("/settings/filters/\(first.id)", status: 500)
        await #expect(throws: (any Error).self) {
            _ = try await harness.services.saveFilter(draft(from: "b.example"), replacing: first.id, for: account.id)
        }
        #expect(try await harness.services.filters(for: account.id).count == 2)
    }

    @Test func deletingAFilterRemovesItAndAnUnknownAccountThrows() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        let saved = try await harness.services.saveFilter(draft(from: "a.example"), replacing: nil, for: account.id)
        try await harness.services.deleteFilter(id: saved.id, for: account.id)
        #expect(try await harness.services.filters(for: account.id).isEmpty)
        await #expect(throws: AppServicesError.unknownAccount) { try await harness.services.filters(for: AccountID("nobody")) }
        await #expect(throws: AppServicesError.unknownAccount) { try await harness.services.deleteFilter(id: "x", for: AccountID("nobody")) }
    }

    @Test func resettingTheCacheKeepsTheAccountsAndDownloadsTheMailAgain() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 2)
        try await harness.services.resetCache()
        #expect(try await harness.store.accounts().map(\.id) == [account.id])
        let source = await harness.services.makeDataSource()
        #expect(await eventually { await source.threads(for: ThreadQuery(scope: .all, mailbox: .system(.inbox))).count == 2 })
        #expect(try harness.tokens.load(account: "alice@example.test") != nil)
    }

    @Test func theTestNotificationIsPostedForTheFirstAccount() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        await harness.services.postTestNotification()
        let posted = await harness.notifications.posted
        #expect(posted.count == 1 && posted.first?.payload.accountID == account.id)
    }

    @Test func aSignInCodeInNewMailIsPublishedForTheHUD() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test")
        let arrivals = LoginBox()
        let stream = harness.services.loginCodes
        let reader = Task { for await arrival in stream { arrivals.append(arrival) } }
        defer { reader.cancel() }
        let gmail = harness.gmail("alice@example.test")
        gmail.addMessage(
            thread: "c1", subject: "Your verification code", from: "Forge <no-reply@example.test>", body: "Your verification code is 482913. It expires soon."
        )
        gmail.addMessage(thread: "c2", subject: "Lunch?", body: "Are we still on for noon?")
        await harness.services.syncAll()
        #expect(await eventually { !arrivals.all.isEmpty })
        #expect(arrivals.all.count == 1)
        #expect(arrivals.all.first?.kind == .code("482913") && arrivals.all.first?.accountID == account.id)
    }

    @Test func cacheUsageListsTheAccountsWithData() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let usage = try await harness.services.cacheUsage()
        #expect(usage.contains { $0.accountID == account.id })
    }
}
