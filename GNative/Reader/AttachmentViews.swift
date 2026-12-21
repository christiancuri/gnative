import AppKit
import GNCore
import GNDesign
import GNWeb
import QuickLookUI
import SwiftUI

/// Attachments of a message card: 112 pt thumbnails for images (radius 8), a row with icon, name and size for the rest,
/// and the "N files, X MB · Save all" line. Clicking an image opens Quick Look.
struct AttachmentsView: View {
    let model: ConversationViewModel
    let message: ConversationMessage

    private var images: [ConversationAttachment] { message.attachments.filter { $0.isImage && $0.previewData != nil } }
    private var files: [ConversationAttachment] { message.attachments.filter { !($0.isImage && $0.previewData != nil) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !images.isEmpty {
                HStack(spacing: 8) {
                    ForEach(images) { attachment in Thumbnail(attachment: attachment) { openPreview(attachment) } }
                    Spacer(minLength: 0)
                }
            }
            HStack(alignment: .center, spacing: 8) {
                ForEach(files) { attachment in
                    FileChip(attachment: attachment) { open(attachment) }
                }
                Spacer(minLength: 8)
                if message.attachments.count > 1 || images.count == 1 {
                    Text(ConversationFormatting.attachmentSummary(message.attachments))
                        .font(GNFont.control)
                        .foregroundStyle(GNToken.text3.color)
                        .lineLimit(1)
                    Button { model.downloadAttachments(of: message.id) } label: {
                        Label("Save all", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(GNSecondaryButtonStyle())
                }
            }
        }
    }

    private func open(_ attachment: ConversationAttachment) {
        guard let key = model.currentKey else { return }
        model.perform(.openAttachment(key, messageID: message.id, attachmentID: attachment.id))
    }

    private func openPreview(_ attachment: ConversationAttachment) {
        QuickLookController.shared.show(attachment)
    }
}

private struct Thumbnail: View {
    let attachment: ConversationAttachment
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let data = attachment.previewData, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    GNToken.bgInset.color
                }
            }
            .frame(width: 150, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous).strokeBorder(GNToken.border.color))
        }
        .buttonStyle(.plain)
        .help(attachment.filename)
        .accessibilityLabel("\(attachment.filename), \(attachment.sizeText). Opens Quick Look")
    }
}

private struct FileChip: View {
    let attachment: ConversationAttachment
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(GNToken.danger.color)
                Text(attachment.filename).font(GNFont.title).foregroundStyle(GNToken.text.color).lineLimit(1)
                Text(attachment.sizeText).font(GNFont.mono).foregroundStyle(GNToken.text3.color)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(GNToken.bgSurface.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).strokeBorder(GNToken.border.color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(attachment.filename), \(attachment.sizeText)")
    }

    private var symbol: String {
        if attachment.mimeType == "application/pdf" { return "doc.richtext" }
        if attachment.mimeType.hasPrefix("image/") { return "photo" }
        if attachment.mimeType.contains("zip") { return "doc.zipper" }
        return "doc"
    }
}

/// Quick Look for the image attachments (the bytes are written to a private temporary file first).
@MainActor
final class QuickLookController: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookController()
    private var url: URL?

    func show(_ attachment: ConversationAttachment) {
        guard let data = attachment.previewData else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gnative-quicklook", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent(UUID().uuidString + "-" + (attachment.filename as NSString).lastPathComponent)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        url = file
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { 1 }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { url as NSURL? }
    }
}
