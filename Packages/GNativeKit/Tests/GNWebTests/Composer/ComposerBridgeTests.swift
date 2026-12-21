import Foundation
@testable import GNWeb
import Testing
import WebKit

struct ComposerBridgeParsingTests {
    @Test func parsesTheFiveMessages() {
        #expect(ComposerBridgeMessage.parse(#"{"type":"ready"}"#) == .ready)
        #expect(ComposerBridgeMessage.parse(#"{"type":"change"}"#) == .change)
        #expect(ComposerBridgeMessage.parse(#"{"type":"empty","empty":true}"#) == .empty(true))
        #expect(ComposerBridgeMessage.parse(#"{"type":"images","bytes":2048}"#) == .images(2048))
        var state = EditorFormatState()
        state.bold = true
        state.alignment = "center"
        state.link = "https://example.com"
        state.selectionIsCollapsed = false
        let raw = #"{"type":"state","state":{"bold":true,"align":"center","link":"https://example.com","collapsed":false,"ul":false}}"#
        #expect(ComposerBridgeMessage.parse(raw) == .state(state))
    }

    @Test func rejectsEverythingElse() {
        #expect(ComposerBridgeMessage.parse(#"{"type":"openUrl","url":"file:///etc/passwd"}"#) == nil)
        #expect(ComposerBridgeMessage.parse(#"{"type":"empty"}"#) == nil)
        #expect(ComposerBridgeMessage.parse("not json") == nil)
        #expect(ComposerBridgeMessage.parse(42) == nil)
        #expect(ComposerBridgeMessage.parse(#"{"type":"images","bytes":-5}"#) == .images(0))
    }

    @Test func themeOnlyAcceptsHexColours() {
        let theme = ComposerTheme(text: "#112233", background: "red; } body{", muted: "#abcdef", rule: "#000000", link: "url(x)", isDark: true)
        #expect(Set(theme.declarations.keys) == ["--gn-text", "--gn-muted", "--gn-rule"])
    }
}

/// Runs the real editor page in a web view: the bridge in both directions.
@MainActor
struct ComposerEditorPageTests {
    func ready() async -> ComposerEditorController? {
        let controller = ComposerEditorController(placeholder: "Message")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.webView
        for _ in 0..<100 where !controller.isReady { try? await Task.sleep(for: .milliseconds(100)) }
        return controller.isReady ? controller : nil
    }

    @Test func pageLoadsAndRoundTripsHTML() async throws {
        let controller = try #require(await ready())
        var empties: [Bool] = []
        controller.onEmpty = { empties.append($0) }
        controller.setContent("<div>Hello <b>there</b></div>")
        #expect(await controller.plainText() == "Hello there")
        #expect(await controller.html().contains("<b>there</b>"))
        #expect(empties.last == false)
        controller.setContent("")
        #expect(await controller.plainText() == "")
        #expect(empties.last == true)
    }

    @Test func execFormatsAndReportsState() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div>abc</div>")
        controller.exec(.insertText, argument: "X")
        controller.exec(.bold)
        controller.exec(.insertText, argument: "Y")
        let html = await controller.html()
        #expect(html.contains("<b>Y</b>"))
    }

    private func selectAllAndExec(_ controller: ComposerEditorController, _ command: EditorCommand) async throws {
        _ = try await controller.webView.callAsyncJavaScript(
            "document.getElementById('editor')?.focus(); document.execCommand('selectAll', false); return 1;",
            arguments: [:], in: nil, contentWorld: .world(name: "gn-composer")
        )
        controller.exec(command)
    }

    @Test func formatMenuCommandsChangeTheBody() async throws {
        let cases: [(EditorCommand, String)] = [
            (.quoteIncrease, "<blockquote"), (.dashedList, "<ul"), (.codeBlock, "monospace"), (.code, "monospace"),
            (.bigger, "size="), (.indent, "<blockquote"),
        ]
        for (command, expected) in cases {
            let controller = try #require(await ready())
            controller.setContent("<div>abc</div>")
            try await selectAllAndExec(controller, command)
            let html = await controller.html()
            #expect(html.contains(expected), "\(command): \(html)")
        }
    }

    @Test func serializeAddsTheSignatureAndStripsScripts() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div>Hi</div><script>alert(1)</script>")
        let html = await controller.serialize(SerializeOptions(signatureHTML: "<div>Lia</div>"))
        #expect(html.contains("gmail_signature"))
        #expect(html.contains("Lia"))
        #expect(!html.contains("<script"))
    }

    @Test func aiDraftStreamsIntoTheBody() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div>Hi,</div>")
        controller.aiDraftChunk("Line one\nLi")
        controller.aiDraftChunk("ne two")
        controller.aiDraftFinish()
        let text = await controller.plainText()
        #expect(text.contains("Line one"))
        #expect(text.contains("Line two"))
    }

    @Test func themeVariablesReachThePage() async throws {
        let controller = try #require(await ready())
        controller.apply(theme: ComposerTheme(text: "#010203", background: "#ffffff", muted: "#999999", rule: "#cccccc", link: "#0000ff", isDark: false))
        let value = try await controller.webView.callAsyncJavaScript(
            "return document.documentElement.style.getPropertyValue('--gn-text');", arguments: [:], in: nil, contentWorld: .world(name: "gn-composer")
        )
        #expect(value as? String == "#010203")
    }
}
