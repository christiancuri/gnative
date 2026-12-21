@testable import GNWeb
import Testing

@Suite("Navigation policy")
struct NavigationPolicyTests {
    @Test func ourSchemeLoadsDocumentsOnlyAsNonUserNavigation() {
        #expect(NavigationPolicy.decide("x-gn://app/t/1/m/0?r=2", kind: .other) == .allow)
        #expect(NavigationPolicy.decide("x-gn://app/t/1", kind: .other) == .allow)
        for url in ["x-gn://app/t/1/c/0/logo", "x-gn://app/r/thread.css", "x-gn://app/x", "x-gn://evil/t/1/m/0"] {
            #expect(NavigationPolicy.decide(url, kind: .other) == .cancel, "\(url)")
        }
        for kind in [NavigationKind.linkActivated, .formSubmitted, .backForward, .reload, .formResubmitted] {
            #expect(NavigationPolicy.decide("x-gn://app/t/1/m/1", kind: kind) == .cancel, "\(kind)")
        }
    }

    @Test func clickedWebLinksOpenInTheBrowser() {
        #expect(NavigationPolicy.decide("https://example.com/a?b=1", kind: .linkActivated) == .openExternally("https://example.com/a?b=1"))
        #expect(NavigationPolicy.decide("HTTP://example.com", kind: .linkActivated) == .openExternally("HTTP://example.com"))
        #expect(NavigationPolicy.decide("tel:+5500000000", kind: .linkActivated) == .openExternally("tel:+5500000000"))
    }

    @Test func mailtoGoesToTheComposer() {
        #expect(NavigationPolicy.decide("mailto:ana@example.com?subject=hi", kind: .linkActivated) == .mailto("mailto:ana@example.com?subject=hi"))
    }

    @Test func automaticNavigationsToTheWebAreCancelled() {
        for url in ["https://evil.test/", "http://evil.test/", "mailto:a@b.example", "tel:1"] {
            #expect(NavigationPolicy.decide(url, kind: .other) == .cancel, "\(url)")
        }
        #expect(NavigationPolicy.decide("https://evil.test/", kind: .formSubmitted) == .cancel)
    }

    @Test func dangerousSchemesAreCancelledEvenWhenClicked() {
        let urls = [
            "javascript:alert(1)", "JaVaScRiPt:alert(1)", "data:text/html,<b>x</b>", "file:///etc/hosts", "ftp://x.test/",
            "blob:x-gn://app/1", "vbscript:x", "x-apple.systempreferences:com.apple.preference.security",
            "smb://x.test/share", "facetime://x", "", "no scheme", "://",
        ]
        for url in urls {
            #expect(NavigationPolicy.decide(url, kind: .linkActivated) == .cancel, "\(url)")
        }
    }

    @Test func aboutBlankOnlyForInternalLoads() {
        #expect(NavigationPolicy.decide("about:blank", kind: .other) == .allow)
        #expect(NavigationPolicy.decide("about:blank", kind: .linkActivated) == .cancel)
        #expect(NavigationPolicy.decide("about:srcdoc", kind: .other) == .cancel)
    }

    @Test func schemeParsingIsStrict() {
        #expect(NavigationPolicy.scheme(of: "HTTPS://x") == "https")
        #expect(NavigationPolicy.scheme(of: "  mailto:a") == "mailto")
        for bad in ["", ":x", "1http://x", "ht tp://x", "http//x", "h\ttp://x"] {
            #expect(NavigationPolicy.scheme(of: bad) == nil, "\(bad)")
        }
    }
}
