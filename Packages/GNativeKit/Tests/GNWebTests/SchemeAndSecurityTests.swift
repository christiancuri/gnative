import Foundation
@testable import GNWeb
import Testing

@Suite("x-gn scheme and security headers")
struct SchemeAndSecurityTests {
    @Test func routesRoundTrip() {
        #expect(GNScheme.parse(GNScheme.messageURL(generation: 3, index: 7, revision: 2)) == .message(generation: 3, index: 7))
        let cid = GNScheme.cidURL(generation: 1, index: 0, contentID: "logo@x.example")
        #expect(GNScheme.parse(cid) == .cid(generation: 1, index: 0, contentID: "logo@x.example"))
        #expect(GNScheme.parse("x-gn://app/t/9") == .thread(generation: 9))
        #expect(GNScheme.parse("X-GN://APP/t/9") == .thread(generation: 9))
    }

    @Test func contentIDsWithSpecialCharactersSurvive() {
        let id = "a b/c?d#e%f<g>"
        let url = GNScheme.cidURL(generation: 1, index: 2, contentID: id)
        #expect(!url.dropFirst(10).contains(" "))
        #expect(GNScheme.parse(url) == .cid(generation: 1, index: 2, contentID: id))
    }

    @Test func foreignOrMalformedURLsAreNotRoutes() {
        let urls = [
            "x-gn://other/t/1", "x-gn://app", "x-gn://app/", "x-gn://app/t", "x-gn://app/t/x", "x-gn://app/t/-1", "x-gn://app/t/1/m",
            "x-gn://app/t/1/m/a", "x-gn://app/t/1/c/0/", "x-gn://appx/t/1", "https://app/t/1", "x-gn:/app/t/1", "x-gn://app/t/1/m/0/extra",
            "x-gn://app/t/99999999999",
        ]
        for url in urls { #expect(GNScheme.parse(url) == nil, "\(url)") }
    }

    @Test func messageCSPForbidsEveryFormOfScriptAndEmbedding() {
        for remote in [RemoteContent.blocked, .imagesAllowed] {
            let csp = ContentSecurity.messageCSP(remote)
            #expect(ContentSecurity.directive("default-src", in: csp) == ["'none'"])
            let denied = ["script-src", "object-src", "frame-src", "child-src", "connect-src", "media-src", "worker-src", "manifest-src", "form-action"]
            for name in denied + ["base-uri"] {
                #expect(ContentSecurity.directive(name, in: csp) == ["'none'"], "\(name) in \(csp)")
            }
            #expect(!csp.contains("unsafe-eval"))
            // 'unsafe-inline' is only for styles.
            for part in csp.split(separator: ";") where part.contains("'unsafe-inline'") {
                #expect(part.trimmingCharacters(in: .whitespaces).hasPrefix("style-src"))
            }
        }
    }

    @Test func imagesAreLocalUnlessRemoteIsAllowed() {
        let blocked = ContentSecurity.messageCSP(.blocked)
        #expect(ContentSecurity.directive("img-src", in: blocked) == ["x-gn:", "data:"])
        #expect(!blocked.contains("http"))
        let allowed = ContentSecurity.messageCSP(.imagesAllowed)
        #expect(ContentSecurity.directive("img-src", in: allowed) == ["x-gn:", "data:", "https:", "http:"])
        // Allowing images does not free fonts, styles, media or connections.
        #expect(ContentSecurity.directive("font-src", in: allowed) == ["data:"])
        #expect(ContentSecurity.directive("connect-src", in: allowed) == ["'none'"])
    }

    @Test func resourceCSPSandboxesEverything() {
        let csp = ContentSecurity.resourceCSP
        #expect(ContentSecurity.directive("default-src", in: csp) == ["'none'"])
        #expect(csp.contains("sandbox"))
        #expect(ContentSecurity.directive("script-src", in: csp) == nil)
    }

    @Test func commonHeadersHardenEveryResponse() {
        let headers = ContentSecurity.commonHeaders
        #expect(headers["X-Content-Type-Options"] == "nosniff")
        #expect(headers["Referrer-Policy"] == "no-referrer")
        #expect(headers["Cache-Control"] == "no-store")
    }

    // MARK: Responder

    private func served(remote: RemoteContent = .blocked) -> ServedMessage {
        let document = MessageDocument(html: "<p>hello</p>", report: RemoteContentReport())
        let logo = InlineResource(data: Data([1, 2, 3]), mimeType: "image/png")
        return ServedMessage(generation: 4, index: 1, document: document, inline: ["logo": logo], remote: remote)
    }

    @Test func servesTheDocumentWithItsCSP() {
        let answer = MessageResponder.respond(to: GNScheme.messageURL(generation: 4, index: 1), served: served(remote: .imagesAllowed))
        #expect(answer.status == 200)
        #expect(answer.headers["Content-Type"] == "text/html; charset=utf-8")
        #expect(answer.headers["Content-Security-Policy"] == ContentSecurity.messageCSP(.imagesAllowed))
        #expect(String(data: answer.body, encoding: .utf8) == "<p>hello</p>")
    }

    @Test func resolvesCidToTheInlinePartWithASandbox() {
        let answer = MessageResponder.respond(to: GNScheme.cidURL(generation: 4, index: 1, contentID: "logo"), served: served())
        #expect(answer.status == 200)
        #expect(answer.headers["Content-Type"] == "image/png")
        #expect(answer.headers["Content-Security-Policy"] == ContentSecurity.resourceCSP)
        #expect(answer.body == Data([1, 2, 3]))
    }

    @Test func otherGenerationsMessagesAndUnknownPartsAre404() {
        let urls = [
            GNScheme.messageURL(generation: 5, index: 1), GNScheme.messageURL(generation: 4, index: 2),
            GNScheme.cidURL(generation: 4, index: 1, contentID: "nope"), GNScheme.cidURL(generation: 3, index: 1, contentID: "logo"),
            "https://example.com/", "x-gn://app/r/thread.css",
        ]
        for url in urls { #expect(MessageResponder.respond(to: url, served: served()).status == 404, "\(url)") }
        #expect(MessageResponder.respond(to: GNScheme.messageURL(generation: 4, index: 1), served: nil).status == 404)
    }
}
