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
    /// No provider: the bar shows a popover with "Set up AI…".
    var aiNotConfigured = false
    private(set) var aiStage: AIBarStage = .idle
    /// The message of the last failure, shown in the bar with Retry.
    private(set) var aiError: String?
    private(set) var aiFeedback: AIFeedback?
    private(set) var aiUndoDepth = 0
    private(set) var aiRedoDepth = 0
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
    @ObservationIgnored private var lastInstruction = ""

    init(model: ComposerModel, ai: any AIComposeService) {
        self.model = model
        self.ai = ai
        controller = ComposerEditorController(placeholder: model.mode == .new ? "" : "Write your reply…")
        controller.onChange = { [weak self] in self?.bodyChanged() }
        controller.onEmpty = { [weak self] empty in self?.model.bodyIsEmpty = empty }
        controller.onFormat = { [weak self] state in self?.format = state }
        controller.onImageBytes = { [weak self] bytes in self?.imageBytes = bytes }
        controller.onAIBar = { [weak self] in self?.openAIBar() }
    }

    /// Puts the body and the signature in the editor, once.
    func start() {
        guard !started else { return }
        started = true
        controller.setContent(model.bodyHTML)
        syncSignature()
        controller.focusStart()
        // A composer opened from "Draft with AI" in the reply box comes with the bar already open.
        if model.isAIBarOpen { openAIBar() }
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
    var aiCanUndo: Bool { aiUndoDepth > 0 }
    var aiCanRedo: Bool { aiRedoDepth > 0 }

    /// Opens the AI bar (the toolbar button, ⌘J, "/" in an empty body). Without a provider it explains and offers "Set up AI…".
    func openAIBar() {
        model.isAIBarOpen = true
        aiError = nil
        Task { [weak self] in
            guard let self else { return }
            if await ai.availability() == .notConfigured { aiNotConfigured = true; return }
            await refreshStage()
        }
    }

    func closeAIBar() {
        stopAI()
        aiNotConfigured = false
        aiError = nil
        model.aiPrompt = ""
        model.isAIBarOpen = false
        controller.focus()
    }

    /// The bar asks for a description while the body is empty, and for a change once there is text to change.
    private func refreshStage() async {
        guard !model.isAIWriting else { return }
        let text = await controller.userText()
        aiStage = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .idle : .refine
    }

    /// Return in the bar: a description writes a draft, or changes the text already there. An empty description on a reply writes
    /// a suitable reply; on a refine it polishes.
    func submitAI() { generate(instruction: model.aiPrompt) }

    func apply(_ action: AIRefineAction) { generate(instruction: action.instruction) }

    func retryAI() { generate(instruction: lastInstruction) }

    private func generate(instruction raw: String) {
        let instruction = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isAIWriting else { return }
        aiTask?.cancel()
        aiError = nil
        aiNotConfigured = false
        aiFeedback = nil
        lastInstruction = instruction
        model.aiDidStart()
        aiStage = .writing
        let context = model.mode.isReply ? model.source?.plainText : nil
        let sender = model.from.name
        aiTask = Task { [weak self, ai, controller] in
            guard let self else { return }
            defer { if !Task.isCancelled { model.aiDidFinish() } }
            if await ai.availability() == .notConfigured {
                aiNotConfigured = true
                await refreshStageAfterFinish()
                return
            }
            let existing = await controller.userText().trimmingCharacters(in: .whitespacesAndNewlines)
            let refining = !existing.isEmpty
            // A new message needs a description; a reply can do without one.
            if !refining, instruction.isEmpty, context == nil {
                aiStage = .idle
                return
            }
            let original = await controller.aiBegin(refine: refining)
            if Task.isCancelled { controller.aiDraftCancel(); return }
            let stream: AsyncThrowingStream<String, any Error>
            if refining {
                let change = instruction.isEmpty ? AIRefineAction.polish.instruction : instruction
                stream = ai.refine(AIRefineRequest(text: original, instruction: change, replyContext: context, senderName: sender))
            } else {
                stream = ai.draft(AIDraftRequest(
                    prompt: instruction, subject: model.subject, recipients: model.to, replyContext: context, senderName: sender
                ))
            }
            do {
                for try await chunk in stream {
                    if Task.isCancelled { break }
                    controller.aiDraftChunk(chunk)
                }
                if Task.isCancelled { controller.aiDraftCancel(); return }
                if await controller.aiDraftFinish() {
                    aiUndoDepth += 1
                    aiRedoDepth = 0
                    model.aiPrompt = ""
                    aiStage = .refine
                } else {
                    // The provider ended without a word.
                    aiError = "The AI didn’t write anything."
                    await refreshStageAfterFinish()
                }
            } catch {
                controller.aiDraftCancel()
                if Task.isCancelled { return }
                if (error as? AIComposeError) == .notConfigured { aiNotConfigured = true } else { aiError = "Couldn’t write the draft." }
                await refreshStageAfterFinish()
            }
        }
    }

    private func refreshStageAfterFinish() async {
        let text = await controller.userText()
        aiStage = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .idle : .refine
    }

    /// Stop: whatever the AI had written is dropped and the body is as it was.
    func stopAI() {
        guard model.isAIWriting else { return }
        aiTask?.cancel()
        controller.aiDraftCancel()
        model.aiDidFinish()
        Task { await refreshStage() }
    }

    func undoAI() {
        Task { [weak self] in
            guard let self else { return }
            if await controller.aiUndo() {
                aiUndoDepth -= 1
                aiRedoDepth += 1
            } else {
                aiUndoDepth = 0
                aiRedoDepth = 0
            }
            await refreshStage()
        }
    }

    func redoAI() {
        Task { [weak self] in
            guard let self else { return }
            if await controller.aiRedo() {
                aiRedoDepth -= 1
                aiUndoDepth += 1
            } else {
                aiUndoDepth = 0
                aiRedoDepth = 0
            }
            await refreshStage()
        }
    }

    /// Thumbs up or down on the last result; the choice stays on this device (no telemetry). Tapping it again clears it.
    func rate(_ value: AIFeedback) { aiFeedback = aiFeedback == value ? nil : value }

    func dismissAIMessage() {
        aiNotConfigured = false
        aiError = nil
    }
}

enum AIBarStage: Hashable {
    /// Empty body: "Describe your message".
    case idle
    case writing
    /// Text in the body: "Describe your change", with the quick actions.
    case refine
}

enum AIFeedback: Hashable {
    case up, down
}
