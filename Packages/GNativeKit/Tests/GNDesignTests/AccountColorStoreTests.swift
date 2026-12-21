import Foundation
@testable import GNDesign
import Testing

@MainActor
@Suite("AccountColorStore")
struct AccountColorStoreTests {
    private func makeDefaults() throws -> UserDefaults {
        let name = "gn.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func newAccountsGetDistinctRandomFreeColours() throws {
        let store = AccountColorStore(defaults: try makeDefaults(), generator: SeededGenerator(seed: 5))
        var seen = Set<AccountTint>()
        for index in 0..<16 { seen.insert(store.ensureTint(for: "a\(index)")) }
        // 16 accounts, 16 colours: every pick was among the free ones, so all are distinct.
        #expect(seen.count == 16)
        // Idempotent.
        #expect(store.ensureTint(for: "a0") == store.tint(for: "a0"))
        // A 17th account falls back to any colour.
        #expect(AccountPalette.entries.map(\.tint).contains(store.ensureTint(for: "extra")))
    }

    @Test func removedColourBecomesFreeAgain() throws {
        let store = AccountColorStore(defaults: try makeDefaults(), generator: SeededGenerator(seed: 3))
        for index in 0..<15 { store.ensureTint(for: "a\(index)") }
        let freed = try #require(store.tint(for: "a4"))
        store.removeTint(for: "a4")
        let free = AccountPalette.free(excluding: store.colors.values)
        #expect(free.count == 2)
        #expect(free.contains(freed))
        #expect(free.contains(store.ensureTint(for: "new")))
    }

    @Test func persistsUnderTheDocumentedKey() throws {
        let defaults = try makeDefaults()
        let store = AccountColorStore(defaults: defaults)
        store.ensureTint(for: "a1")
        store.setCustomColor(hex: "#336699", for: "a2")

        let stored = try #require(defaults.dictionary(forKey: "gn.pref.account-colors") as? [String: String])
        #expect(Set(stored.keys) == ["a1", "a2"])

        let reloaded = AccountColorStore(defaults: defaults)
        #expect(reloaded.tint(for: "a1") == store.tint(for: "a1"))
        #expect(reloaded.tint(for: "a2") == store.tint(for: "a2"))
        #expect(reloaded.tint(for: "missing") == nil)
    }

    @Test func customColourStoresAPassingPair() throws {
        let store = AccountColorStore(defaults: try makeDefaults())
        let tint = try #require(store.setCustomColor(hex: "#FFEE00", for: "a1"))
        #expect(AccountContrast.report(for: tint).passes)
        #expect(store.setCustomColor(hex: "bad", for: "a1") == nil)
        #expect(store.tint(for: "a1") == tint)
    }

    @Test func ignoresCorruptStoredValues() throws {
        let defaults = try makeDefaults()
        defaults.set(["a1": "garbage", "a2": "#FF6A4D|#D83B1E"], forKey: AccountColorStore.defaultsKey)
        let store = AccountColorStore(defaults: defaults)
        #expect(store.tint(for: "a1") == nil)
        #expect(store.tint(for: "a2")?.darkHex == "#FF6A4D")
    }
}
