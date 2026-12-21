import Foundation
@testable import GNWeb
import Testing

@Suite("Message document")
struct MessageDocumentTests {
    private let dark = MessageAppearance(
        isDark: true, textHex: "#E6E8EE", secondaryTextHex: "#A3AAB8", linkHex: "#5AA2FF", ruleHex: "#3A3F4B", codeBackgroundHex: "#1A1D24"
    )

    private func build(_ html: String?, text: String = "", appearance: MessageAppearance? = nil, inline: Set<String> = []) -> MessageDocument {
        MessageDocument.build(html: html, plainText: text, inlineContentIDs: inline, generation: 2, index: 3, appearance: appearance ?? dark)
    }

    @Test func removesScriptsFramesFormsHandlersAndBase() {
        let hostile = """
        <html><head><title>x</title><meta http-equiv="refresh" content="0;url=https://evil.test"><base href="https://evil.test/">\
        <link rel="stylesheet" href="https://evil.test/a.css"><script>alert(1)</script></head>\
        <body onload="steal()"><iframe src="https://evil.test"></iframe><form action="https://evil.test"><input name=a></form>\
        <a href="javascript:alert(1)">go</a><img src="https://ok.example/a.png" onerror="x()"><object data="x"></object><p>kept</p></body></html>
        """
        let html = build(hostile).html
        let forbiddenTexts = ["alert(1)", "<iframe", "<form", "<input", "<base", "<link", "http-equiv", "onload", "onerror", "<object", "javascript:"]
        for forbidden in forbiddenTexts + ["evil.test/a.css"] {
            #expect(!html.contains(forbidden), "\(forbidden)")
        }
        #expect(html.contains("<p>kept</p>"))
        #expect(html.contains("go</a>"))
    }

    @Test func plainTextIsEscapedAndLinked() {
        let html = build(nil, text: "a <b> & c\nsee https://example.com/x?y=1, ok").html
        #expect(html.contains("a &lt;b&gt; &amp; c"))
        #expect(html.contains("<a href=\"https://example.com/x?y=1\">https://example.com/x?y=1</a>"))
        #expect(!html.contains("<b>"))
    }

    @Test func inlinePartsAreRewrittenOnlyWhenTheyExist() {
        let html = build("<img src=\"cid:logo\"><img src=\"cid:gone\">", inline: ["logo"]).html
        #expect(html.contains(GNScheme.cidURL(generation: 2, index: 3, contentID: "logo")))
        #expect(html.contains("cid:gone"))
    }

    @Test func reportsBlockedImagesAndTrackers() {
        let source = """
        <img src="https://cdn.example.com/hero.png"><img src="https://cdn.example.com/p.gif" width="1" height="1">\
        <img src="https://n.list-manage.com/track/open.php?u=1"><div style="background:url(https://cdn.example.com/bg.png)"></div>
        """
        let document = build(source)
        #expect(document.report.remoteImageCount == 2)
        #expect(document.report.blockedTrackers == ["cdn.example.com", "n.list-manage.com"])
        #expect(document.report.hasBlockedImages)
        #expect(!document.html.contains("track/open"))
        #expect(build("<p>hi</p>").report.isEmpty)
    }

    @Test func darkThemeFollowsThePreferenceForBackgrounds() {
        let withColours = "<table bgcolor=\"#ffffff\"><tr><td style=\"color:#000\">x</td></tr></table>"
        #expect(build(withColours).html.contains("invert(0.92)"))
        #expect(!build("<p>plain</p>").html.contains("invert(0.92)"))
        var paper = dark
        paper.darkBackgrounds = false
        let light = build(withColours, appearance: paper).html
        #expect(!light.contains("invert(0.92)"))
        #expect(light.contains("background: #ffffff"))
        var lightMode = dark
        lightMode.isDark = false
        #expect(!build(withColours, appearance: lightMode).html.contains("invert(0.92)"))
    }

    @Test func documentUses14pxWithOneAndAHalfLineHeight() {
        #expect(build("<p>x</p>").html.contains("14px/1.5"))
    }
}
