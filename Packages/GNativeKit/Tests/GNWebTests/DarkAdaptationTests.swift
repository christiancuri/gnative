import Foundation
@testable import GNWeb
import Testing

/// SW-78: true dark adaptation, table fidelity and image-only mailers. Fictitious HTML modelled on the reported senders.
@Suite("Dark adaptation")
struct DarkAdaptationTests {
    private let appearance = MessageAppearance(
        isDark: true, backgroundHex: "#16181D", textHex: "#E6E8EE", secondaryTextHex: "#A3AAB8", linkHex: "#5AA2FF", ruleHex: "#3A3F4B",
        codeBackgroundHex: "#1A1D24"
    )
    private let page = RGBColor(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255)

    private func build(_ html: String, remote: Bool = false) -> String {
        MessageDocument.build(html: html, plainText: "", generation: 1, index: 0, appearance: appearance, preventTracking: true).html
    }

    private func colour(_ hex: String) -> RGBColor {
        guard case .solid(let value)? = CSSColorParser.parse(hex) else { return RGBColor(red: 0, green: 0, blue: 0) }
        return value
    }

    private func hexes(after property: String, in html: String) -> [RGBColor] {
        let html = html.components(separatedBy: "class=\"gn-body\">").last ?? html
        let pattern = "(?<![\\w-])" + property + "\\s*[:=]\\s*\"?(#[0-9a-fA-F]{6})"
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            Range(match.range(at: 1), in: html).map { colour(String(html[$0])) }
        }
    }

    private let openAILike = """
    <table width="100%" bgcolor="#ffffff"><tr><td style="background-color:#ffffff;font-family:sans-serif">
    <table bgcolor="#ffffff"><tr><td bgcolor="#ffffff"><img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" width="32" height="32"></td></tr></table>
    <h1 style="color:#202123">Your plan</h1><p style="color:#353740">Thanks for subscribing.</p><p style="color:#6e6e80">Receipt 0001</p>
    <a href="https://example.com/a" style="background-color:#10a37f;color:#ffffff;padding:8px">Open dashboard</a></td></tr></table>
    """
    private let gitHubLike = """
    <style>.card { background: #f6f8fa; border: 1px solid #d0d7de; color: #24292f } a.link { color: #0969da }</style>
    <div class="card"><p>Pull request merged</p><a class="link" href="https://example.com/pr">View it</a></div>
    """
    private let betterStackLike = """
    <table width="100%" bgcolor="#0e1116"><tr><td style="background:#0e1116;color:#e6edf3"><h2 style="color:#ffffff">Incident resolved</h2>
    <p style="color:#9da7b3">Fictional monitor is up again.</p>
    <div style="background:#ffffff;color:#111111;padding:8px">Light card inside</div></td></tr></table>
    """
    private let xLike = """
    <table width="100%" bgcolor="#000000"><tr><td style="background-color:#000000"><h1 style="color:#ffffff">Confirm</h1>
    <p style="color:#2f3336">Your code is 123456</p><a style="background:#000000;border:1px solid #eff3f4;color:#ffffff">Confirm</a></td></tr></table>
    """
    private let actionsTable = """
    <table width="600" style="width:600px"><tr><th width="120" style="text-align:left">Status</th><th>Job</th></tr>
    <tr><td width="120"><img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" width="16" height="16"> Failed</td><td>build</td></tr></table>
    """

    @Test func aLightMailBecomesTrulyDark() {
        let html = build(openAILike)
        let backgrounds = hexes(after: "background-color", in: html) + hexes(after: "bgcolor", in: html)
        #expect(!backgrounds.isEmpty)
        // Every neutral surface is dark; the brand button keeps its colour.
        for background in backgrounds where background != colour("#10a37f") { #expect(background.oklab.lightness < 0.3) }
        let text = hexes(after: "color", in: html)
        // Body text (the three paragraph colours) reads on the adapted dark background at 7:1.
        #expect(text.count >= 3, "\(text.map(\.hex)) in \(html)")
        for shade in text.prefix(3) { #expect(RGBColor.contrast(shade, page) >= 7, "\(shade.hex) \(RGBColor.contrast(shade, page)) in \(html)") }
        #expect(html.contains("#10a37f"))
    }

    @Test func theBrandButtonKeepsItsHueAndItsTextReads() {
        let html = build(openAILike)
        #expect(html.contains("background-color:#10a37f"))
        #expect(html.contains("width=\"32\""))
        #expect(!html.contains("filter"))
    }

    @Test func styleSheetColoursAreAdaptedToo() {
        let html = build(gitHubLike)
        #expect(!html.contains("#f6f8fa"))
        #expect(!html.contains("#24292f"))
        #expect(html.contains("border: 1px solid #"))
        #expect(!html.contains("#d0d7de"))
        // Blue link colour keeps its hue (blue dominant) but is lightened to read.
        let link = hexes(after: "color", in: html).last
        #expect(link != nil)
        if let link {
            #expect(link.blue > link.red)
            #expect(RGBColor.contrast(link, page) >= 4.5)
        }
    }

    @Test func aMailThatIsAlreadyDarkPassesThrough() {
        let adapted = DarkAdaptation.adapt(betterStackLike)
        #expect(adapted == betterStackLike)
        let document = MessageDocument.build(html: betterStackLike, plainText: "", generation: 1, index: 0, appearance: appearance)
        #expect(!document.usesPaper)
        #expect(document.html.contains("#0e1116"))
        #expect(document.html.contains("background:#ffffff"))
    }

    @Test func aSendersOwnDarkStylesAreHonoured() {
        let html = "<style>@media (prefers-color-scheme: dark) { .b { background:#000 } } .b { background:#ffffff }</style><div class=\"b\">x</div>"
        #expect(DarkAdaptation.adapt(html) == html)
    }

    @Test func aBlackPanelStaysBlackAndItsDarkTextBecomesLight() {
        let html = build(xLike)
        #expect(html.contains("bgcolor=\"#000000\""))
        let black = colour("#000000")
        for shade in hexes(after: "color", in: html) { #expect(RGBColor.contrast(shade, black) >= 7) }
    }

    @Test func imagesAreNeverTouched() {
        let image = "<img src=\"data:image/gif;base64,R0lGODlhAQABAAAAACw=\" style=\"background-color:#ffffff\" width=\"40\">"
        let source = "<table bgcolor=\"#ffffff\"><tr><td>\(image)</td></tr></table>"
        let html = build(source)
        #expect(html.contains("src=\"data:image/gif;base64,R0lGODlhAQABAAAAACw=\""))
        #expect(!html.contains("filter") && !html.contains("invert"))
    }

    // MARK: Table fidelity

    @Test func widthsSurviveAndNarrowColumnsDoNotCollapse() {
        let document = build(actionsTable)
        #expect(document.contains("<th width=\"120\""))
        #expect(document.contains("width=\"16\" height=\"16\""))
        #expect(document.contains("style=\"width:600px\""))
        #expect(!document.contains("break-all"))
        #expect(!document.contains("overflow-wrap: anywhere"))
        #expect(document.contains(".gn-body td, .gn-body th { overflow-wrap: normal; word-break: normal; }"))
        #expect(document.contains(".gn-body td img, .gn-body th img { max-width: none; }"))
    }

    // MARK: Image-only mailers

    @Test func contentImagesOnAMailerDomainRenderAndPixelsDoNot() {
        let source = """
        <table width="600"><tr><td><a href="https://click.mailgun.org/c/1"><img src="https://img.mailgun.org/c/hero.png" width="600"></a></td></tr>
        <tr><td><img src="https://email.mailgun.org/img/banner.jpg" width="600" height="120"></td></tr></table>
        <img src="https://email.mailgun.org/o/abc123" width="1" height="1"><img src="https://email.mailgun.org/o/def456">
        """
        let document = MessageDocument.build(html: source, plainText: "", generation: 1, index: 0, appearance: appearance)
        #expect(document.html.contains("https://img.mailgun.org/c/hero.png"))
        #expect(document.html.contains("https://email.mailgun.org/img/banner.jpg"))
        #expect(!document.html.contains("abc123"))
        #expect(!document.html.contains("def456"))
        #expect(document.report.remoteImageCount == 2)
        #expect(document.report.blockedTrackers == ["email.mailgun.org"])
    }

    @Test func theNetworkRulesKeepMailerContentImages() throws {
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(ContentRules.blockTrackers.utf8)) as? [[String: Any]])
        let filters = rules.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        #expect(!filters.contains("^https?://[^/]*mailgun\\.org/"))
        #expect(filters.contains("^https?://[^/]*mailgun\\.org/o/"))
    }
}
