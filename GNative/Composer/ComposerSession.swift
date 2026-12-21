import AppKit
import Foundation
import GNCore
import GNWeb
import Observation
import UniformTypeIdentifiers

/// What one open composer needs besides its model: the editor, the files behind the attachments and the AI stream.
@MainActor
@Observable
final class ComposerSession {
    let model: ComposerModel
    let controller: ComposerEditorController
    private(set) var format = EditorFormatState()
    private(set) var aiNotConfigured = false
    private(set) var aiFailed = false
    private(set) var imageBytes = 0
    /// View ▸ Show Format Bar.
    var showsFormatBar = true
    /// Edit ▸ Insert Template…: the view opens its templates popover when this changes.
    private(set) var templatesRequest = 0

    @ObservationIgnored private let ai: any AIComposeService
    @ObservationIgnored private var attachmentURLs: [String: URL] = [:]
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init(model: ComposerModel, ai: any AIComposeService) {
        self.model = model
        self.ai = ai
        controller = ComposerEditorController(placeholder: model.mode == .new ? "" : "Write your reply…")
        controller.onChange = { [weak self] in self?.bodyChanged() }
        controller.onEmpty = { [weak self] empty in self?.model.bodyIsEmpty = empty }
        controller.onFormat = { [weak self] state in self?.format = state }
        controller.onImageBytes = { [weak self] bytes in self?.imageBytes = bytes }
    }

    /// Puts the body and the signature in the editor, once.
    func start() {
        guard !started else { return }
        started = true
        controller.setContent(model.bodyHTML)
        syncSignature()
        controller.focusStart()
    }

    func requestTemplates() { templatesRequest += 1 }

    /// Format ▸ Add Link…: asks for the address and links the selection.
    func addLink() {
        let alert = NSAlert()
        alert.messageText = "Add Link"
        alert.informativeText = "Enter the address the selected text should open."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = format.link ?? "https://"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let address = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
        controller.exec(.link, argument: address)
    }

    func syncSignature() {
        controller.setSignature(model.selectedSignature?.html ?? "", dashes: true, beforeQuote: true)
    }

    func apply(theme: ComposerTheme) { controller.apply(theme: theme) }

    // MARK: Draft

    private func bodyChanged() {
        model.bodyEdited()
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            await save()
        }
    }

    func save() async {
        let html = await controller.html()
        let text = await controller.plainText()
        model.requestSave(html: html, plainText: text)
    }

    func stop() {
        saveTask?.cancel()
        aiTask?.cancel()
    }

    // MARK: Attachments

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose files to attach"
        guard panel.runModal() == .OK else { return }
        attach(panel.urls)
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .gif]
        panel.message = "Choose an image to insert"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        insertImage(at: url)
    }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
            let attachment = ComposerAttachment(
                filename: url.lastPathComponent, byteCount: values?.fileSize ?? 0,
                mimeType: values?.contentType?.preferredMIMEType ?? "application/octet-stream", fileURL: url
            )
            attachmentURLs[attachment.id] = url
            model.addAttachment(attachment)
        }
    }

    func url(for attachmentID: String) -> URL? { attachmentURLs[attachmentID] }

    func remove(_ attachment: ComposerAttachment) {
        attachmentURLs[attachment.id] = nil
        model.removeAttachment(id: attachment.id)
    }

    /// Inserts a small image inline as a `data:` URL (the editor weighs it).
    func insertImage(at url: URL) {
        guard let data = try? Data(contentsOf: url), data.count < 10_000_000,
              let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType, type.hasPrefix("image/") else { return }
        controller.insertHTML("<img src=\"data:\(type);base64,\(data.base64EncodedString())\">")
    }

    // MARK: Templates

    func insert(_ template: ComposerTemplate) {
        let result = model.applyTemplate(template)
        controller.insertHTML(result.html)
    }

    // MARK: AI

    var isAIWriting: Bool { model.isAIWriting }

    /// "Draft with AI": streams the text into the body, above the signature and the quote.
    func draftWithAI(prompt: String) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.isAIWriting else { return }
        aiTask?.cancel()
        aiFailed = false
        model.aiDidStart()
        let request = AIDraftRequest(
            prompt: text, subject: model.subject, recipients: model.to, replyContext: model.source?.plainText, senderName: model.from.name
        )
        aiTask = Task { [weak self, ai] in
            guard let self else { return }
            if await ai.availability() == .notConfigured {
                aiNotConfigured = true
                model.aiDidFinish()
                return
            }
            do {
                for try await chunk in ai.draft(request) {
                    if Task.isCancelled { break }
                    controller.aiDraftChunk(chunk)
                }
                if Task.isCancelled { controller.aiDraftCancel() } else { controller.aiDraftFinish() }
            } catch {
                controller.aiDraftCancel()
                aiFailed = true
            }
            model.aiDidFinish()
            if !Task.isCancelled { model.aiPrompt = ""; model.isAIBarOpen = false }
        }
    }

    func stopAI() {
        aiTask?.cancel()
        controller.aiDraftCancel()
        model.aiDidFinish()
    }

    func dismissAIMessage() {
        aiNotConfigured = false
        aiFailed = false
    }
}
