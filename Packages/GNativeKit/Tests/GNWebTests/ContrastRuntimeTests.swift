import Foundation
@testable import GNWeb
import Testing
import WebKit

/// SW-80: colours the static pass cannot resolve (rgba, hsl, class rules, var()) and the runtime safety net.
@Suite("Contrast runtime")
@MainActor
struct ContrastRuntimeTests {
    private let appearance = MessageAppearance(
        isDark: true, backgroundHex: "#16181D", textHex: "#E6E8EE", secondaryTextHex: "#A3AAB8", linkHex: "#5AA2FF", ruleHex: "#3A3F4B",
        codeBackgroundHex: "#1A1D24"
    )

    /// Text colours that only the real cascade knows: a custom property and a keyword inherited from a class rule.
    static let cascadeOnly = """
    <style>:root { --ink: #202124; } .card { background: #ffffff; } .ink { color: var(--ink); } .quiet { color: rgb(60 64 67 / 100%); }</style>
    <div class="card"><h1 id="head" class="ink">Security alert</h1><p id="body" class="ink">A fictional account was used.</p>
    <p id="foot" class="quiet">You received this because of a fictional setting.</p></div>
    """

    private func colour(_ text: String) throws -> GNWeb.RGBColor {
        let numbers = text.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).filter { !$0.isEmpty }.compactMap(Double.init)
        let values = try #require(numbers.count >= 3 ? numbers : nil)
        return GNWeb.RGBColor(red: values[0] / 255, green: values[1] / 255, blue: values[2] / 255)
    }

    // MARK: Static parsing

    @Test func parsesTranslucentHslAndNamedColours() throws {
        guard case .translucent(let black, let alpha)? = CSSColorParser.parse("rgba(0, 0, 0, 0.87)") else { Issue.record("rgba"); return }
        #expect(black.luminance == 0 && abs(alpha - 0.87) < 0.001)
        guard case .solid(let grey)? = CSSColorParser.parse("hsl(0, 0%, 40%)") else { Issue.record("hsl"); return }
        #expect(abs(grey.red - 0.4) < 0.01 && abs(grey.green - 0.4) < 0.01)
        guard case .solid(let red)? = CSSColorParser.parse("hsl(120deg 100% 25%)") else { Issue.record("hsl space"); return }
        #expect(red.green > 0.45 && red.red < 0.01)
        guard case .translucent? = CSSColorParser.parse("#00000080") else { Issue.record("hex alpha"); return }
        #expect(CSSColorParser.parse("dimgray") != nil)
        #expect(CSSColorParser.parse("transparent") == .inherit)
        #expect(CSSColorParser.parse("rgba(0,0,0,0)") == .inherit)
    }

    @Test func translucentTextIsRepairedAgainstItsBackground() throws {
        let page = GNWeb.RGBColor(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255)
        let html = "<div style=\"background:#ffffff\"><p style=\"color:rgba(0,0,0,.87)\">x</p></div><p style=\"color:hsl(0,0%,10%)\">y</p>"
        let result = ContrastRepair.repair(html, pageBackground: page, pageText: GNWeb.RGBColor(red: 0.9, green: 0.9, blue: 0.9)).html
        // On the white card rgba(0,0,0,.87) is fine and stays; on the dark page hsl(0,0%,10%) is not and is repaired, !important.
        #expect(result.contains("rgba(0,0,0,.87)"))
        #expect(result.contains("!important"))
        #expect(!result.contains("hsl(0,0%,10%)"))
    }

    @Test func translucentTextInAStyleSheetIsAdaptedKeepingItsAlpha() {
        let html = "<style>.h { color: rgba(0, 0, 0, 0.87) } .c { background: hsl(0, 0%, 98%) }</style><div class=\"c\"><h1 class=\"h\">x</h1></div>"
        let adapted = DarkAdaptation.adapt(html)
        #expect(!adapted.contains("rgba(0, 0, 0, 0.87)"))
        #expect(adapted.contains("0.87)"))
        #expect(!adapted.contains("hsl(0, 0%, 98%)"))
    }

    // MARK: Runtime pass in a real web view

    @Test func theRuntimePassRepairsWhatTheStaticPassCannotSee() async throws {
        let document = MessageDocument.build(html: Self.cascadeOnly, plainText: "", generation: 1, index: 0, appearance: appearance)
        let controller = MessageWebController()
        await controller.load(ServedMessage(generation: 1, index: 0, document: document, inline: [:], remote: .blocked))
        let webView = controller.webView
        var done = false
        var repairs = 0
        for _ in 0..<100 where !done {
            try await Task.sleep(for: .milliseconds(50))
            let marker = try? await webView.evaluateJavaScript("document.documentElement.getAttribute('data-gn-contrast')")
            repairs = Int((marker as? String) ?? "") ?? 0
            done = repairs > 0
        }
        #expect(done, "the runtime pass never reported")
        // The static pass cannot resolve var() and the class rules, so the runtime pass is what fixed them.
        #expect(repairs >= 2)
        let script = """
        ['head', 'body', 'foot'].map(function (id) {
          var el = document.getElementById(id), bg = null;
          for (var n = el; n && !bg; n = n.parentElement) {
            var c = getComputedStyle(n).backgroundColor;
            if (c && c !== 'rgba(0, 0, 0, 0)' && c !== 'transparent') bg = c;
          }
          return [getComputedStyle(el).color, bg || getComputedStyle(document.documentElement).getPropertyValue('--gn-page-bg')];
        })
        """
        let rows = try #require(try await webView.evaluateJavaScript(script) as? [[String]])
        #expect(rows.count == 3)
        for row in rows {
            let text = try colour(row[0])
            let background = try row[1].hasPrefix("#") ? #require(CSSColorParser.parse(row[1])).solidColour() : colour(row[1])
            #expect(GNWeb.RGBColor.contrast(text, background) >= 4.5, "\(row)")
        }
    }
}

private extension ParsedColor {
    func solidColour() -> GNWeb.RGBColor {
        if case .solid(let value) = self { return value }
        return GNWeb.RGBColor(red: 0, green: 0, blue: 0)
    }
}
