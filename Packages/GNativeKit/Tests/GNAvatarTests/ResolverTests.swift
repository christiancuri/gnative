import Foundation
@testable import GNAvatar
import os
import Testing

private let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
private let svgLogo = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 8 8\"><circle cx=\"4\" cy=\"4\" r=\"3\" fill=\"#123\"/></svg>"

private func png(_ tag: String) -> Data { pngHeader + Data(tag.utf8) }

/// DNS and HTTP in one fake (no real network), with logs of what was asked.
private final class FakeNet: AvatarFetching, DNSResolving {
    private struct State {
        var http: [String: Data] = [:]
        var txt: [String: [String]] = [:]
        var httpLog: [String] = []
        var dnsLog: [String] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func http(_ url: String, _ body: Data) { state.withLock { $0.http[url] = body } }
    func http(_ url: String, _ body: String) { http(url, Data(body.utf8)) }
    func txt(_ name: String, _ value: String) { state.withLock { $0.txt[name] = [value] } }
    func clearHTTP() { state.withLock { $0.http.removeAll() } }
    func clearLogs() { state.withLock { $0.httpLog.removeAll(); $0.dnsLog.removeAll() } }
    var requests: [String] { state.withLock { $0.httpLog } }
    var lookups: [String] { state.withLock { $0.dnsLog } }
    var silent: Bool { state.withLock { $0.httpLog.isEmpty && $0.dnsLog.isEmpty } }

    func get(_ url: URL, maxBytes: Int, scope: FetchScope) async throws(FetchError) -> Fetched {
        let body = state.withLock { state -> Data? in
            state.httpLog.append(url.absoluteString)
            return state.http[url.absoluteString]
        }
        guard let body else { throw .status }
        guard body.count <= maxBytes else { throw .tooLarge }
        return Fetched(body: body, finalURL: url)
    }

    func txt(_ name: String) async throws(DNSError) -> [String] {
        state.withLock { state -> [String] in
            state.dnsLog.append(name)
            return state.txt[name] ?? []
        }
    }
}

private final class Rig {
    let net = FakeNet()
    let clock = OSAllocatedUnfairLock<UInt64>(initialState: 1_000_000)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gn-avatar-\(UUID().uuidString)")
    let resolver: AvatarResolver

    init() {
        let net = net
        let clock = clock
        resolver = AvatarResolver(directory: directory, dns: net, fetcher: net, clock: { clock.withLock { $0 } })
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func advance(days: UInt64, hours: UInt64 = 0) { clock.withLock { $0 += days * 24 * 3600 + hours * 3600 } }

    func read(_ image: AvatarImage?) throws -> Data { try Data(contentsOf: #require(image).fileURL) }
}

@Suite("GNAvatar resolver")
struct ResolverTests {
    @Test func contactPhotoBeatsOwnPhotoBeatsLogos() async throws {
        let rig = Rig()
        rig.net.http("https://photos.example/c.png", png("contact"))
        rig.net.http("https://photos.example/me.png", png("me"))
        rig.net.http("https://example.com/apple-touch-icon.png", png("icon"))
        // Only the domain icon.
        _ = await rig.resolver.refreshSenders(["ana@example.com", "me@example.com"])
        #expect(rig.resolver.avatar(for: "ana@example.com")?.kind == .favicon)
        // The user's own profile photo is good for the account's address.
        let own = await rig.resolver.ingestOwnPhoto(address: "me@example.com", url: "https://photos.example/me.png")
        #expect(own.addresses == ["me@example.com"])
        let me = rig.resolver.avatar(for: "ME@example.com")
        #expect(me?.kind == .contact)
        #expect(try rig.read(me) == png("me"))
        #expect(rig.resolver.avatar(for: "ana@example.com")?.kind == .favicon)
        // The contact photo beats the profile photo and the logo.
        let contact = await rig.resolver.ingestContactPhotos([ContactPhoto(address: "me@example.com", url: "https://photos.example/c.png")])
        #expect(contact.addresses == ["me@example.com"])
        #expect(try rig.read(rig.resolver.avatar(for: "me@example.com")) == png("contact"))
    }

    @Test func bimiBeatsFaviconAndSkipsTheIconRequest() async throws {
        let rig = Rig()
        rig.net.txt("default._bimi.example.com", "v=BIMI1; l=https://cdn.example.net/logo.svg;")
        rig.net.http("https://cdn.example.net/logo.svg", svgLogo)
        rig.net.http("https://example.com/apple-touch-icon.png", png("icon"))
        let updated = await rig.resolver.refreshSenders(["a@mail.example.com", "b@example.com"])
        #expect(updated.addresses == ["a@mail.example.com", "b@example.com"])
        // The subdomain falls back to the organizational domain's record.
        #expect(rig.net.lookups.count == 3, Comment(rawValue: "\(rig.net.lookups)"))
        #expect(rig.net.lookups.contains("default._bimi.mail.example.com"))
        for address in ["a@mail.example.com", "b@example.com"] {
            let image = try #require(rig.resolver.avatar(for: address))
            #expect(image.kind == .bimi)
            #expect(image.fileURL.pathExtension == "svg")
            #expect(try rig.read(image) == Data(svgLogo.utf8))
        }
        #expect(!rig.net.requests.contains { $0.contains("apple-touch") }, Comment(rawValue: "\(rig.net.requests)"))
    }

    @Test func faviconOrderTypesAndDomainLimits() async throws {
        let rig = Rig()
        // apple-touch-icon is missing; favicon.ico answers HTML (soft 404); the home page points at icons.
        rig.net.http("https://example.com/favicon.ico", "<html>not found</html>")
        rig.net.http("https://example.com/", """
        <link rel="icon" href="https://cdn.other.com/evil.png"><link rel="icon" href="//ext.other.org/e.png">
        <link rel="shortcut icon" href="/img/i.png"><link rel="icon" href="http://example.com/insecure.png">
        """)
        rig.net.http("https://cdn.other.com/evil.png", png("evil"))
        rig.net.http("https://ext.other.org/e.png", png("evil2"))
        rig.net.http("https://example.com/insecure.png", png("insecure"))
        rig.net.http("https://example.com/img/i.png", png("good"))
        _ = await rig.resolver.refreshSenders(["a@example.com"])
        let image = rig.resolver.avatar(for: "a@example.com")
        #expect(image?.kind == .favicon)
        #expect(try rig.read(image) == png("good"))
        let requests = rig.net.requests
        #expect(Array(requests.prefix(3)) == ["https://example.com/apple-touch-icon.png", "https://example.com/favicon.ico", "https://example.com/"])
        // Never talks to another domain nor over http.
        #expect(requests.allSatisfy { $0.hasPrefix("https://example.com/") }, Comment(rawValue: "\(requests)"))
    }

    @Test func sizeAndTypeLimits() async throws {
        let rig = Rig()
        // BIMI: an SVG with script, one too big, and one that is not an SVG.
        rig.net.txt("default._bimi.evil.com", "v=BIMI1; l=https://evil.com/a.svg")
        rig.net.http("https://evil.com/a.svg", "<svg><script>x()</script></svg>")
        rig.net.txt("default._bimi.big.com", "v=BIMI1; l=https://big.com/a.svg")
        rig.net.http("https://big.com/a.svg", "<svg>" + String(repeating: " ", count: 70 * 1024) + "</svg>")
        rig.net.txt("default._bimi.html.com", "v=BIMI1; l=https://html.com/a.svg")
        rig.net.http("https://html.com/a.svg", "<html></html>")
        // Icon: too big (over 256 KB) and HTML in disguise.
        rig.net.http("https://huge.com/apple-touch-icon.png", pngHeader + Data(count: 257 * 1024))
        rig.net.http("https://huge.com/favicon.ico", "<!doctype html>")
        let all = ["a@evil.com", "a@big.com", "a@html.com", "a@huge.com"]
        let updated = await rig.resolver.refreshSenders(all)
        #expect(updated.isEmpty, Comment(rawValue: "\(updated)"))
        for address in all {
            #expect(rig.resolver.avatar(for: address) == nil, Comment(rawValue: address))
        }
        // An icon just under the limit passes.
        rig.net.http("https://ok.com/apple-touch-icon.png", pngHeader + Data(count: 200 * 1024))
        #expect(await rig.resolver.refreshSenders(["a@ok.com"]).addresses == ["a@ok.com"])
    }

    @Test func genericDomainsNeverUseDomainIconsButKeepContactPhotos() async throws {
        let rig = Rig()
        rig.net.http("https://gmail.com/apple-touch-icon.png", png("g"))
        rig.net.http("https://photos.example/p.png", png("person"))
        let all = ["bob@gmail.com", "x@outlook.com", "y@yahoo.co.uk", "z@hotmail.fr", "w@icloud.com"]
        #expect(await rig.resolver.refreshSenders(all).isEmpty)
        #expect(rig.net.silent, Comment(rawValue: "\(rig.net.requests) \(rig.net.lookups)"))
        #expect(all.allSatisfy { rig.resolver.avatar(for: $0) == nil })
        // A contact photo of a Gmail address still counts.
        _ = await rig.resolver.ingestContactPhotos([ContactPhoto(address: "bob@gmail.com", url: "https://photos.example/p.png")])
        #expect(rig.resolver.avatar(for: "bob@gmail.com")?.kind == .contact)
    }

    @Test func optionOffHidesLogosAndStopsFetching() async throws {
        let rig = Rig()
        rig.net.http("https://example.com/apple-touch-icon.png", png("icon"))
        rig.net.http("https://photos.example/p.png", png("person"))
        _ = await rig.resolver.refreshSenders(["a@example.com"])
        #expect(rig.resolver.avatar(for: "a@example.com") != nil)
        #expect(rig.resolver.showSenderLogos)

        rig.resolver.showSenderLogos = false
        rig.net.clearLogs()
        #expect(rig.resolver.avatar(for: "a@example.com") == nil, "cached logos are hidden")
        #expect(await rig.resolver.refreshSenders(["b@other.com"]).isEmpty)
        #expect(rig.net.silent)
        // The contact photo goes on.
        _ = await rig.resolver.ingestContactPhotos([ContactPhoto(address: "a@example.com", url: "https://photos.example/p.png")])
        #expect(rig.resolver.avatar(for: "a@example.com")?.kind == .contact)
        // Back on, the cached logo returns without network.
        rig.resolver.showSenderLogos = true
        #expect(rig.resolver.avatar(for: "b@example.com") != nil)
    }

    @Test func avatarLookupNeverTouchesTheNetwork() async throws {
        let rig = Rig()
        rig.net.http("https://example.com/apple-touch-icon.png", png("icon"))
        #expect(rig.resolver.avatar(for: "a@example.com") == nil)
        #expect(rig.net.silent, "reading a message must not generate traffic")
        _ = await rig.resolver.refreshSenders(["a@example.com"])
        rig.net.clearLogs()
        for _ in 0..<3 {
            #expect(rig.resolver.avatar(for: "a@example.com") != nil)
            #expect(rig.resolver.avatar(for: "unknown@nowhere.org") == nil)
            #expect(rig.resolver.avatar(for: "not an address") == nil)
        }
        #expect(rig.net.silent)
    }

    @Test func cacheTTLHitsSevenDaysMissesOneDay() async throws {
        let rig = Rig()
        rig.net.http("https://hit.com/apple-touch-icon.png", png("v1"))
        let both = ["a@hit.com", "a@miss.com"]
        #expect(await rig.resolver.refreshSenders(both).addresses == ["a@hit.com"])
        #expect(!rig.net.requests.isEmpty)
        // Right after: all cached, no request, nothing updated.
        rig.net.clearLogs()
        #expect(await rig.resolver.refreshSenders(both).isEmpty)
        #expect(rig.net.silent)
        // After 1 day only the miss is tried again.
        rig.advance(days: 1)
        rig.net.http("https://miss.com/favicon.ico", Data([0, 0, 1, 0, 1, 0, 1]) + Data("x".utf8))
        let afterDay = await rig.resolver.refreshSenders(both)
        #expect(afterDay.addresses == ["a@miss.com"])
        #expect(rig.net.requests.allSatisfy { $0.contains("miss.com") }, Comment(rawValue: "\(rig.net.requests)"))
        // After 7 days the hit is fetched again; with the same content nobody is told.
        rig.advance(days: 7)
        rig.net.clearLogs()
        let sameContent = await rig.resolver.refreshSenders(both)
        #expect(sameContent.isEmpty, Comment(rawValue: "\(sameContent)"))
        #expect(rig.net.requests.contains { $0.contains("hit.com") })
        // New content: tells.
        rig.net.http("https://hit.com/apple-touch-icon.png", png("v2"))
        rig.advance(days: 8)
        let changed = await rig.resolver.refreshSenders(both)
        #expect(changed.addresses.contains("a@hit.com"), Comment(rawValue: "\(changed)"))
        #expect(try rig.read(rig.resolver.avatar(for: "a@hit.com")) == png("v2"))
    }

    @Test func failedRefreshKeepsTheStaleImageAndDoesNotInsist() async throws {
        let rig = Rig()
        rig.net.http("https://example.com/apple-touch-icon.png", png("v1"))
        _ = await rig.resolver.refreshSenders(["a@example.com"])
        rig.advance(days: 8)
        rig.net.clearHTTP()
        #expect(await rig.resolver.refreshSenders(["a@example.com"]).isEmpty)
        #expect(try rig.read(rig.resolver.avatar(for: "a@example.com")) == png("v1"))
        rig.net.clearLogs()
        _ = await rig.resolver.refreshSenders(["a@example.com"])
        #expect(rig.net.silent, "the failure is cached")
    }

    @Test func contactPhotosRefetchOnlyWhenURLChangesOrExpires() async throws {
        let rig = Rig()
        rig.net.http("https://photos.example/1.png", png("one"))
        rig.net.http("https://photos.example/2.png", png("two"))
        func photo(_ url: String) -> [ContactPhoto] { [ContactPhoto(address: "Ana@Example.com", url: url)] }
        #expect(await rig.resolver.ingestContactPhotos(photo("https://photos.example/1.png")).addresses == ["ana@example.com"])
        rig.net.clearLogs()
        #expect(await rig.resolver.ingestContactPhotos(photo("https://photos.example/1.png")).isEmpty)
        #expect(rig.net.silent)
        let changed = await rig.resolver.ingestContactPhotos(photo("https://photos.example/2.png"))
        #expect(changed.addresses == ["ana@example.com"])
        #expect(try rig.read(rig.resolver.avatar(for: "ana@example.com")) == png("two"))
        // A download failure does not erase the photo and is not redone the same day.
        rig.advance(days: 8)
        rig.net.clearHTTP()
        #expect(await rig.resolver.ingestContactPhotos(photo("https://photos.example/2.png")).isEmpty)
        #expect(try rig.read(rig.resolver.avatar(for: "ana@example.com")) == png("two"))
        rig.net.clearLogs()
        _ = await rig.resolver.ingestContactPhotos(photo("https://photos.example/2.png"))
        #expect(rig.net.silent)
        // A non-image, junk URLs and junk addresses are refused.
        rig.net.http("https://photos.example/html", "<html>")
        let cases = [("b@example.com", "https://photos.example/html"), ("c@example.com", "not a url"),
                     ("not-an-address", "https://photos.example/1.png")]
        for (address, url) in cases {
            let updated = await rig.resolver.ingestContactPhotos([ContactPhoto(address: address, url: url)])
            #expect(updated.isEmpty, Comment(rawValue: address))
            #expect(rig.resolver.avatar(for: address) == nil)
        }
    }

    @Test func theSharedDomainIsFetchedOnce() async throws {
        let rig = Rig()
        rig.net.http("https://example.com/apple-touch-icon.png", png("icon"))
        let many = (0..<20).map { "user\($0)@example.com" }
        let updated = await rig.resolver.refreshSenders(many)
        #expect(updated.addresses.count == 20)
        #expect(rig.net.requests == ["https://example.com/apple-touch-icon.png"])
        #expect(rig.net.lookups == ["default._bimi.example.com"])
    }
}

/// Counts how many downloads run at the same time.
private final class SlowNet: AvatarFetching {
    private let counts = OSAllocatedUnfairLock(initialState: (inflight: 0, peak: 0))

    var peak: Int { counts.withLock { $0.peak } }

    func get(_ url: URL, maxBytes: Int, scope: FetchScope) async throws(FetchError) -> Fetched {
        counts.withLock { state in
            state.inflight += 1
            state.peak = max(state.peak, state.inflight)
        }
        try? await Task.sleep(for: .milliseconds(20))
        counts.withLock { $0.inflight -= 1 }
        guard url.path == "/apple-touch-icon.png" else { throw .status }
        return Fetched(body: png("x"), finalURL: url)
    }
}

@Suite("GNAvatar concurrency")
struct ResolverConcurrencyTests {
    @Test func atMostFourDownloadsRunAtOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gn-avatar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let net = SlowNet()
        let resolver = AvatarResolver(directory: directory, dns: FakeNet(), fetcher: net)
        let many = (0..<40).map { "a@site\($0).test" }
        let updated = await resolver.refreshSenders(many)
        #expect(updated.addresses.count == 40)
        #expect((2...4).contains(net.peak), Comment(rawValue: "peak \(net.peak)"))
    }
}
