import Foundation
@testable import GNWeb
import Testing
import WebKit

struct ComposerBridgeParsingTests {
    @Test func parsesTheFiveMessages() {
        #expect(ComposerBridgeMessage.parse(#"{"type":"ready"}"#) == .ready)
        #expect(ComposerBridgeMessage.parse(#"{"type":"change"}"#) == .change)
        #expect(ComposerBridgeMessage.parse(#"{"type":"aiBar"}"#) == .aiBar)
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
        await controller.aiDraftFinish()
        let text = await controller.plainText()
        #expect(text.contains("Line one"))
        #expect(text.contains("Line two"))
    }

    private static let reply = "<div><br></div><div class=\"gmail_quote\"><div class=\"gmail_attr\">On Mon, Ana wrote:<br></div>"
        + "<blockquote class=\"gmail_quote\">Quoted words</blockquote></div>"

    @Test func userTextLeavesOutTheQuoteAndTheSignature() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div>Hello Ana</div><div>Second line</div>" + Self.reply)
        controller.setSignature("<div>Lia</div>")
        #expect(await controller.userText() == "Hello Ana\nSecond line")
    }

    @Test func aDraftShowsAShimmerThenTheTextAboveTheQuoteAndNeverInTheMessage() async throws {
        let controller = try #require(await ready())
        controller.setContent(Self.reply)
        #expect(await controller.aiBegin(refine: false) == "")
        let pending = try await controller.webView.callAsyncJavaScript(
            "return document.querySelectorAll('[data-gn-ai-pending]').length;", arguments: [:], in: nil, contentWorld: .world(name: "gn-composer")
        )
        #expect(pending as? Int == 1)
        // A message sent while the placeholder is up carries no trace of it.
        #expect(!(await controller.serialize()).contains("data-gn-ai"))
        controller.aiDraftChunk("Thanks Ana,\nsee you ")
        controller.aiDraftChunk("Friday.")
        #expect(await controller.aiDraftFinish())
        let html = await controller.html()
        #expect(!html.contains("data-gn-ai"))
        let body = await controller.userText()
        #expect(body == "Thanks Ana,\nsee you Friday.")
        let text = await controller.plainText()
        #expect(try #require(text.range(of: "Friday")).lowerBound < #require(text.range(of: "Quoted words")).lowerBound)
    }

    @Test func refiningReplacesTheUsersTextAndStoppingBringsItBack() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div>hey ana, cant make friday</div>" + Self.reply)
        #expect(await controller.aiBegin(refine: true) == "hey ana, cant make friday")
        controller.aiDraftChunk("Hi Ana, ")
        controller.aiDraftCancel()
        #expect(await controller.userText() == "hey ana, cant make friday")
        #expect(!(await controller.html()).contains("gn-ai-dim"))

        #expect(await controller.aiBegin(refine: true) == "hey ana, cant make friday")
        controller.aiDraftChunk("Hi Ana, I can't make Friday.")
        #expect(await controller.aiDraftFinish())
        #expect(await controller.userText() == "Hi Ana, I can't make Friday.")
        #expect((await controller.plainText()).contains("Quoted words"))
    }

    @Test func aiChangesStepBackAndForth() async throws {
        let controller = try #require(await ready())
        controller.setContent("<div><br></div>" + Self.reply)
        #expect(await controller.aiUndo() == false)
        await controller.aiBegin(refine: false)
        controller.aiDraftChunk("First draft")
        await controller.aiDraftFinish()
        let first = await controller.aiBegin(refine: true)
        #expect(first == "First draft")
        controller.aiDraftChunk("Second draft")
        await controller.aiDraftFinish()
        #expect(await controller.userText() == "Second draft")
        #expect(await controller.aiUndo())
        #expect(await controller.userText() == "First draft")
        #expect(await controller.aiUndo())
        #expect(await controller.userText() == "")
        #expect(await controller.aiUndo() == false)
        #expect(await controller.aiRedo())
        #expect(await controller.userText() == "First draft")
        #expect(await controller.aiRedo())
        #expect(await controller.userText() == "Second draft")
        #expect(await controller.aiRedo() == false)
        #expect((await controller.plainText()).contains("Quoted words"))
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
