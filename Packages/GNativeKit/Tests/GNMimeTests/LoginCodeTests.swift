import Foundation
@testable import GNMime
import Testing

@Suite("GNMime login code")
struct LoginCodeTests {
    enum Want { case code(String), link, nothing }

    struct Case {
        var name: String
        var subject: String
        var text: String
        var links: [String]
        var want: Want
    }

    static let table: [Case] = [
        Case(
            name: "en: verification code is",
            subject: "Your verification code",
            text: "Your verification code is 482915. It expires in 10 minutes.",
            links: [],
            want: .code("482915")
        ),
        Case(
            name: "en: code after subject",
            subject: "482915 is your Acme sign-in code",
            text: "Hi,\nuse the code above to sign in.",
            links: [],
            want: .code("482915")
        ),
        Case(
            name: "en: code on its own line",
            subject: "Confirm your email",
            text: "Enter this code to verify your email:\n\n  739204\n\nIf you did not ask for it, ignore this message.",
            links: [],
            want: .code("739204")
        ),
        Case(
            name: "en: one-time password",
            subject: "Your one-time password",
            text: "Your OTP is 5521 and is valid for 5 minutes.",
            links: [],
            want: .code("5521")
        ),
        Case(
            name: "en: grouped digits with space",
            subject: "Security code",
            text: "Your Acme security code: 123 456",
            links: [],
            want: .code("123456")
        ),
        Case(
            name: "en: grouped digits with hyphen",
            subject: "Login code",
            text: "Your login code is 987-654.",
            links: [],
            want: .code("987654")
        ),
        Case(
            name: "en: alphanumeric",
            subject: "Sign in to Acme",
            text: "Your sign in code is K4M9X2.",
            links: [],
            want: .code("K4M9X2")
        ),
        Case(
            name: "en: eight digits",
            subject: "Verify your device",
            text: "Verification code: 12345678",
            links: [],
            want: .code("12345678")
        ),
        Case(
            name: "en: 2fa wording",
            subject: "Two-factor authentication",
            text: "Your 2FA code is 304118",
            links: [],
            want: .code("304118")
        ),
        Case(
            name: "en: passcode",
            subject: "Your passcode",
            text: "Passcode: 6670",
            links: [],
            want: .code("6670")
        ),
        Case(
            name: "pt: código de verificação",
            subject: "Seu código de verificação",
            text: "Seu código de verificação é 305921. Não compartilhe.",
            links: [],
            want: .code("305921")
        ),
        Case(
            name: "pt: código de acesso",
            subject: "Acesso à sua conta",
            text: "Use o código de acesso 884120 para entrar.",
            links: [],
            want: .code("884120")
        ),
        Case(
            name: "es: código de verificación",
            subject: "Tu código de verificación",
            text: "Tu código de verificación es 771204.",
            links: [],
            want: .code("771204")
        ),
        Case(
            name: "es: inicio de sesión",
            subject: "Inicio de sesión",
            text: "Introduce el código 55830 para iniciar sesión.",
            links: [],
            want: .code("55830")
        ),
        Case(
            name: "de: anmeldecode",
            subject: "Ihr Anmeldecode",
            text: "Ihr Anmeldecode lautet 640218.",
            links: [],
            want: .code("640218")
        ),
        Case(
            name: "de: bestätigungscode",
            subject: "Bestätigungscode",
            text: "Ihr Bestätigungscode: 9021",
            links: [],
            want: .code("9021")
        ),
        Case(
            name: "fr: code de vérification",
            subject: "Votre code de vérification",
            text: "Votre code de vérification est 261904.",
            links: [],
            want: .code("261904")
        ),
        Case(
            name: "fr: connexion",
            subject: "Connexion",
            text: "Utilisez le code 118273 pour finaliser votre connexion.",
            links: [],
            want: .code("118273")
        ),
        Case(
            name: "en: code before keyword on the same line",
            subject: "Notice",
            text: "782301 is your verification code for Acme.",
            links: [],
            want: .code("782301")
        ),
        Case(
            name: "link: magic link in html",
            subject: "Sign in to Acme",
            text: "Click the button to sign in.",
            links: ["https://app.example.com/auth/magic?token=aB3dE5gH7jK9mN1pQ3sT5vX7zA9"],
            want: .link
        ),
        Case(
            name: "link: signin path with token",
            subject: "Your sign-in link",
            text: "Use this link to sign in: https://example.com/signin/verify/9f8e7d6c5b4a39281706f5e4d3c2b1a0",
            links: [],
            want: .link
        ),
        Case(
            name: "link: login token query",
            subject: "Log in to Acme",
            text: "Tap to log in",
            links: ["https://acme.example.org/login?token=Zx81Lm20Qp77Rt34Vb56Nc90"],
            want: .link
        ),
        Case(
            name: "link: verify with long id",
            subject: "Verify your email",
            text: "Please verify your email to finish signing in.",
            links: ["https://mail.example.net/verify/3b1f0c9a7e5d4c2b8a6f1e0d9c7b5a30"],
            want: .link
        ),
        Case(
            name: "neg: order number",
            subject: "Your order has shipped",
            text: "Order number 483920 is on its way. Verification of delivery required.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: date and time",
            subject: "Meeting confirmation",
            text: "Confirmation: the meeting is on 10/14/2026 at 10:30.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: phone",
            subject: "Verify your contact details",
            text: "Call us at (555) 123-4567 to verify.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: amount",
            subject: "Payment confirmation",
            text: "Your verification payment was $1234.50 charged to your card.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: zip code",
            subject: "Verify your address",
            text: "Verify your address: Postal code 90210, San Francisco.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: brazilian cep",
            subject: "Confirme seu endereço",
            text: "Confirme o código de entrega para o CEP 01310-100.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: card ending",
            subject: "Verification of your card",
            text: "Verification: card ending in 4242 was updated.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: year",
            subject: "Verification notice",
            text: "Copyright © 2026 Acme. All rights reserved. Verification code policy.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: plain newsletter",
            subject: "Our weekly digest",
            text: "Here are five articles we loved this week. Read more on the blog.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: number without keyword",
            subject: "Lunch on Friday?",
            text: "The restaurant is at 12345 Main Street, table for 6.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: tracking number",
            subject: "Package update",
            text: "Tracking number 9400111899 for your login hardware kit.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: all letters",
            subject: "Sign in",
            text: "Your sign in word is ABCDEF.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: promo code",
            subject: "Sale ends today",
            text: "Use promo code 2024 at checkout for a discount.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: unsubscribe link",
            subject: "Weekly news",
            text: "See you next week.",
            links: ["https://news.example.com/unsubscribe/token/9f8e7d6c5b4a39281706f5e4d3c2b1a0"],
            want: .nothing
        ),
        Case(
            name: "neg: link without long token",
            subject: "Sign in to Acme",
            text: "Open the app to sign in.",
            links: ["https://app.example.com/login"],
            want: .nothing
        ),
        Case(
            name: "neg: link in marketing without login keyword",
            subject: "Spring sale",
            text: "Shop now",
            links: ["https://shop.example.com/auth/campaign/9f8e7d6c5b4a39281706f5e4d3c2b1a0"],
            want: .nothing
        ),
        Case(
            name: "neg: code too long",
            subject: "Verification",
            text: "Your verification code is 1234567890123.",
            links: [],
            want: .nothing
        ),
        Case(
            name: "neg: code too short",
            subject: "Verification",
            text: "Your verification code is 123.",
            links: [],
            want: .nothing
        ),
    ]

    @Test func ciAndIdentifierMailIsNotACode() {
        let ci = "[example-org/example-repo] PR run failed: Pull Request Code Check - [Bug] [#1665] Fix login redirect (536b922)"
        let body = "Run failed for Pull Request Code Check\nCommit 536b922 by a contributor\nView workflow run"
        #expect(LoginCodeDetector.detect(subject: ci, text: body) == nil)
        #expect(LoginCodeDetector.detect(subject: ci, text: body, sender: "GitHub <notifications@github.com>") == nil)
        #expect(LoginCodeDetector.detect(subject: "Fix verification flow (536b922)", text: "See commit 536b922.") == nil)
        #expect(LoginCodeDetector.detect(subject: "Sign in failed", text: "Login check for run 4821907 failed.") == nil)
        #expect(LoginCodeDetector.detect(subject: "Order confirmation", text: "Your order #12345678 is confirmed.") == nil)
        #expect(LoginCodeDetector.detect(subject: "Invoice 2026-1234", text: "Your invoice is attached.") == nil)
        #expect(LoginCodeDetector.detect(subject: "Sale", text: "Use promo code SAVE20 at checkout.") == nil)
        #expect(LoginCodeDetector.detect(subject: "Review", text: "Source code review 482915 is ready.") == nil)
    }

    @Test func aGitHubVerificationCodeStillWorks() {
        let found = LoginCodeDetector.detect(
            subject: "[GitHub] Your verification code",
            text: "Your GitHub verification code is 482915.",
            sender: "GitHub <noreply@github.com>"
        )
        #expect(found?.code == "482915")
        let bot = LoginCodeDetector.detect(
            subject: "[GitHub] Your verification code", text: "Your verification code is 482915.", sender: "notifications@github.com"
        )
        #expect(bot?.code == "482915")
    }

    @Test func aLetterCodeNeedsAnOTPLabel() {
        #expect(LoginCodeDetector.detect(subject: "Your verification code", text: "Your verification code: 5A3F9C")?.code == "5A3F9C")
        #expect(LoginCodeDetector.detect(subject: "Your sign-in code", text: "Use code: 536b922 to sign in")?.code == "536b922")
        #expect(LoginCodeDetector.detect(subject: "Login notice", text: "Reference 5A3F9C1 for your records. Thanks for logging in.") == nil)
    }

    @Test func theDetectorMatchesTheWholeTable() throws {
        #expect(Self.table.count >= 30)
        for item in Self.table {
            let links = try item.links.map { try #require(URL(string: $0)) }
            let got = LoginCodeDetector.detect(subject: item.subject, text: item.text, htmlLinks: links)
            switch (item.want, got?.kind) {
            case let (.code(want), .code(code)?): #expect(code == want, Comment(rawValue: item.name))
            case (.link, .link?): break
            case (.nothing, nil): break
            default: Issue.record("\(item.name): expected \(item.want), got \(String(describing: got))")
            }
        }
    }

    @Test func aKeywordCloseToTheCodeIsHighConfidence() throws {
        let found = try #require(LoginCodeDetector.detect(subject: "x", text: "Your verification code is 482915."))
        #expect(found.confidence == .high)
        #expect(found.code == "482915")
        #expect(found.link == nil)
    }

    @Test func aCodeAloneOnALineWithOnlyTheSubjectKeywordIsFoundWithLowerConfidence() throws {
        let text = "Hello,\n\n483920\n\n" + String(repeating: "x ", count: 150) + "\nThanks"
        let found = try #require(LoginCodeDetector.detect(subject: "Your login code", text: text))
        #expect(found.code == "483920")
        #expect(found.confidence <= .high)
    }

    @Test func theCodeWinsOverAWeakerLink() throws {
        let links = [try #require(URL(string: "https://example.com/verify/9f8e7d6c5b4a39281706f5e4d3c2b1a0"))]
        let found = try #require(LoginCodeDetector.detect(subject: "Verification", text: "Your verification code is 482915.", htmlLinks: links))
        #expect(found.code == "482915")
    }

    @Test func theFirstBestCodeWins() throws {
        let found = try #require(LoginCodeDetector.detect(subject: "Code", text: "Your code is 111222. Backup code: 333444."))
        #expect(found.code == "111222")
    }

    @Test func theValueSerializes() throws {
        let found = LoginCode(kind: .code("482915"), confidence: .high)
        let data = try JSONEncoder().encode(found)
        #expect(try JSONDecoder().decode(LoginCode.self, from: data) == found)
        let link = LoginCode(kind: .link(try #require(URL(string: "https://example.com/x"))), confidence: .medium)
        #expect(try JSONDecoder().decode(LoginCode.self, from: JSONEncoder().encode(link)) == link)
    }

    @Test func messageContentExposesTheDetector() throws {
        var content = MessageContent()
        content.headers.subject = "Your verification code"
        content.text = "Your verification code is 482915. It expires in 10 minutes."
        #expect(content.loginCode?.code == "482915")
        content.text = "Nothing to see"
        #expect(content.loginCode == nil)
    }
}
