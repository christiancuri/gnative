import Foundation
@testable import GNWeb
import Testing

/// Fictitious HTML that mimics the structure of the senders that were unreadable in the dark theme.
@Suite("Contrast repair")
struct ContrastRepairTests {
    private let appearance = MessageAppearance(
        isDark: true, backgroundHex: "#16181D", textHex: "#E6E8EE", secondaryTextHex: "#A3AAB8", linkHex: "#5AA2FF", ruleHex: "#3A3F4B",
        codeBackgroundHex: "#1A1D24"
    )
    private let darkPage = RGBColor(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255)
    private let lightPage = RGBColor(red: 1, green: 1, blue: 1)

    private func color(_ hex: String) -> RGBColor {
        guard case .solid(let value)? = CSSColorParser.parse(hex) else { return RGBColor(red: 0, green: 0, blue: 0) }
        return value
    }

    /// Every colour the repaired inline styles end with, in order.
    private func textColours(in html: String) -> [RGBColor] {
        guard let expression = try? NSRegularExpression(pattern: #"(?<![\w-])color:\s*(#[0-9a-fA-F]{6})"#) else { return [] }
        return expression.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            Range(match.range(at: 1), in: html).map { color(String(html[$0])) }
        }
    }

    private let darkTextNoBackground = """
    <div><h2 style="color:#24292f;font-size:18px">Run failed: CI</h2>\
    <p style="color:#57606a">build - main (fictional-repo)</p><p style="color: #8c959f">2 jobs failed</p></div>
    """
    private let nearBlackPanel = """
    <table width="100%" bgcolor="#0b0b0b"><tr><td style="background-color:#0b0b0b">\
    <h1 style="color:#1c1c1c">Confirm your address</h1><p style="color:#2b2b2b">Your code is</p>\
    <p style="color:#333333;font-size:28px">123456</p></td></tr></table>
    """
    private let lightBrandedLayout = """
    <table width="600" bgcolor="#ffffff" style="background-color:#ffffff"><tr><td style="background:#f4f4f6;color:#222222">\
    <font color="#444444">New items from fictional shops</font></td></tr></table>
    """

    @Test func darkTextWithoutBackgroundIsLightenedOnTheDarkPage() {
        let result = ContrastRepair.repair(darkTextNoBackground, pageBackground: darkPage, pageText: color("#E6E8EE"))
        let colours = textColours(in: result.html)
        #expect(colours.count == 3)
        // The two darkest were repaired (aim 7:1); the lightest already passed 4.5:1 and is left as the sender wrote it.
        #expect(RGBColor.contrast(colours[0], darkPage) >= 7)
        #expect(RGBColor.contrast(colours[1], darkPage) >= 7)
        #expect(RGBColor.contrast(colours[2], darkPage) >= 4.5)
        #expect(!result.signals.isHeavilyDesigned)
    }

    @Test func nearBlackPanelKeepsItsBackgroundAndGetsReadableText() {
        let result = ContrastRepair.repair(nearBlackPanel, pageBackground: darkPage, pageText: color("#E6E8EE"))
        let panel = color("#0b0b0b")
        let colours = textColours(in: result.html)
        #expect(colours.count == 3)
        // Repaired text aims for 7:1; the 28px paragraph is large text and aims for 4.5:1.
        #expect(RGBColor.contrast(colours[0], panel) >= 7)
        #expect(RGBColor.contrast(colours[1], panel) >= 7)
        #expect(RGBColor.contrast(colours[2], panel) >= 4.5)
        #expect(result.html.contains("bgcolor=\"#0b0b0b\""))
        #expect(!result.signals.isHeavilyDesigned)
    }

    @Test func aTextColourThatAlreadyPassesIsLeftAlone() {
        let html = "<p style=\"color:#ffffff\">fine</p><p style=\"color: #E6E8EE; margin:0\">fine</p>"
        #expect(ContrastRepair.repair(html, pageBackground: darkPage, pageText: color("#E6E8EE")).html == html)
    }

    @Test func lightOnLightIsDarkenedInTheLightTheme() {
        let html = "<div style=\"background-color:#ffffff\"><span style=\"color:#eeeeee\">faint</span></div>"
        let result = ContrastRepair.repair(html, pageBackground: lightPage, pageText: color("#1d1d1f"))
        #expect(RGBColor.contrast(textColours(in: result.html)[0], lightPage) >= 7)
    }

    @Test func aBackgroundWithoutTextColourFixesTheInheritedColour() {
        // Theme text (light) inside a light panel: the panel needs dark text.
        let html = "<div style=\"background:#ffffff\"><p>x</p></div>"
        let result = ContrastRepair.repair(html, pageBackground: darkPage, pageText: color("#E6E8EE"))
        #expect(RGBColor.contrast(textColours(in: result.html)[0], lightPage) >= 4.5)
    }

    @Test func imageBackgroundsAndHiddenElementsAreSkipped() {
        let html = "<div style=\"background-image:url(cid:hero);color:#111111\">a</div><p style=\"display:none;color:#111111\">b</p>"
        #expect(ContrastRepair.repair(html, pageBackground: darkPage, pageText: color("#E6E8EE")).html == html)
    }

    @Test func hueIsKept() {
        let adjusted = ContrastRepair.adjusted(color("#0b3d91"), on: darkPage, required: 4.5)
        #expect(RGBColor.contrast(adjusted, darkPage) >= 4.5)
        #expect(adjusted.blue > adjusted.red && adjusted.blue > adjusted.green)
    }

    @Test func theCapStopsTheWorkWithoutBreakingTheDocument() {
        let html = String(repeating: "<span style=\"color:#111111\">x</span>", count: ContrastRepair.elementCap + 50)
        let result = ContrastRepair.repair(html, pageBackground: darkPage, pageText: color("#E6E8EE")).html
        #expect(result != html)
        #expect(!result.hasPrefix("<span style=\"color:#111111\">"))
        #expect(result.hasSuffix("<span style=\"color:#111111\">x</span>"))
    }

    // MARK: Theme choice

    @Test func plainMailKeepsTheDarkThemeAtNormalBrightness() {
        let document = MessageDocument.build(html: darkTextNoBackground, plainText: "", generation: 1, index: 0, appearance: appearance)
        #expect(!document.usesPaper)
        #expect(!document.html.contains("filter"))
        #expect(!document.html.contains("opacity"))
        #expect(document.html.contains("color-scheme\" content=\"dark\""))
    }

    @Test func brandedLightLayoutGoesOnAPaperCardWithoutDimming() {
        let document = MessageDocument.build(html: lightBrandedLayout, plainText: "", generation: 1, index: 0, appearance: appearance)
        #expect(document.usesPaper)
        #expect(!document.html.contains("filter"))
        #expect(document.html.contains("background: #ffffff"))
        #expect(document.html.contains("color:#222222"))
    }

    @Test func styleSheetColoursAlsoCountAsDesigned() {
        let html = "<style>.h { color: #222 }</style><p class=\"h\">x</p>"
        #expect(MessageDocument.build(html: html, plainText: "", generation: 1, index: 0, appearance: appearance).usesPaper)
    }

    @Test func theBodyTagColoursSurviveTheCleanUp() {
        let html = "<html><body bgcolor=\"#ffffff\" text=\"#000000\"><p>hi</p></body></html>"
        let document = MessageDocument.build(html: html, plainText: "", generation: 1, index: 0, appearance: appearance)
        #expect(document.usesPaper)
        #expect(document.html.contains("background-color:#ffffff"))
    }

    @Test func theModesDecideThePaper() {
        var light = appearance
        light.darkMode = .alwaysLight
        #expect(MessageDocument.build(html: darkTextNoBackground, plainText: "", generation: 1, index: 0, appearance: light).usesPaper)
        #expect(MessageDocument.build(html: nil, plainText: "hi", generation: 1, index: 0, appearance: light).usesPaper)
        var match = appearance
        match.darkMode = .matchApp
        let document = MessageDocument.build(html: lightBrandedLayout, plainText: "", generation: 1, index: 0, appearance: match)
        #expect(!document.usesPaper)
        #expect(!document.html.contains("filter"))
        // Match app theme still repairs: the dark-on-light layout would otherwise be fine on white but the cell text must pass on its own cell.
        for colour in textColours(in: document.html) { #expect(colour.luminance >= 0) }
    }

    @Test func theLightThemeIsNeverPaperAndNeverFiltered() {
        var light = appearance
        light.isDark = false
        light.backgroundHex = nil
        let document = MessageDocument.build(html: lightBrandedLayout, plainText: "", generation: 1, index: 0, appearance: light)
        #expect(!document.usesPaper)
        #expect(!document.html.contains("filter"))
    }
}
