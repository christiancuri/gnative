import Foundation

/// Deepest `multipart/*` nesting the reader walks; beyond it the part becomes a leaf (a hostile message must not exhaust the stack).
let maxPartDepth = 64

enum PartData: Sendable {
    case none
    case text(String)
    case bytes([UInt8])
}

/// Internal part tree shared by the `raw` and `full` readers; `classify` decides what each part is.
struct Part: Sendable {
    var id = ""
    /// `type/subtype` in lower case.
    var contentType = "text/plain"
    var params: [(name: String, value: String)] = []
    var disposition = Disposition.unspecified
    var filename: String?
    var contentID: String?
    var size = 0
    var data = PartData.none
    var attachmentID: String?
    var children: [Part] = []
    /// Raw reader only: where the body is in the source and how it is transfer-encoded.
    var rawBody: Range<Int>?
    var transferEncoding = "7bit"

    var mainType: String { contentType.split(separator: "/", omittingEmptySubsequences: false).first.map(String.init) ?? "" }
    var subType: String {
        let pieces = contentType.split(separator: "/", omittingEmptySubsequences: false)
        return pieces.count > 1 ? String(pieces[1]) : ""
    }

    func param(_ name: String) -> String? { params.first { $0.name == name }?.value }
    var isMultipart: Bool { mainType == "multipart" }
}

/// Part id of the `index`-th child of `parent` (Gmail's scheme).
func childID(_ parent: String, _ index: Int) -> String {
    parent.isEmpty ? String(index) : "\(parent).\(index)"
}

struct Classified {
    var text: String?
    var html: String?
    var inlineImages: [InlineImage] = []
    var attachments: [Attachment] = []
    var calendars: [CalendarPart] = []
}

/// Decides what each leaf is. Rules:
/// - `multipart/*` are containers, walked in order;
/// - `text/plain` and `text/html` are body unless marked attachment, or named and not first in the container;
/// - `text/calendar` goes to `calendars` (and to attachments when it comes as a file);
/// - a part whose Content-ID the HTML references with `cid:` is an inline image; otherwise an attachment;
/// - `text/x-amp-html` is dropped.
func classify(_ root: Part) -> Classified {
    var texts: [String] = []
    var htmls: [String] = []
    var leaves: [Part] = []
    var calendars: [Part] = []

    func leaf(_ part: Part, firstInContainer: Bool) {
        let attached = part.disposition == .attachment
        let named = part.filename != nil
        let bodyAllowed = !attached && (!named || firstInContainer)
        switch (part.mainType, part.subType) {
        case ("text", "calendar"):
            calendars.append(part)
            if attached || named { leaves.append(part) }
        case ("text", "x-amp-html"):
            break
        case ("text", "plain") where bodyAllowed:
            if case let .text(text) = part.data { texts.append(text) } else { leaves.append(part) }
        case ("text", "html") where bodyAllowed:
            if case let .text(html) = part.data { htmls.append(html) } else { leaves.append(part) }
        default:
            leaves.append(part)
        }
    }

    func walk(_ part: Part, firstInContainer: Bool, depth: Int) {
        if part.isMultipart, depth < maxPartDepth {
            for (index, child) in part.children.enumerated() {
                walk(child, firstInContainer: index == 0, depth: depth + 1)
            }
            return
        }
        leaf(part, firstInContainer: firstInContainer)
    }
    walk(root, firstInContainer: true, depth: 0)

    var result = Classified()
    result.text = texts.isEmpty ? nil : texts.joined(separator: "\n\n")
    result.html = htmls.isEmpty ? nil : htmls.joined(separator: "\n")
    let referenced = Set(result.html.map(HTMLText.cidReferences) ?? [])

    for part in leaves {
        if let cid = part.contentID, referenced.contains(cid.lowercased()) {
            let data: ImageData
            switch (part.data, part.attachmentID) {
            case let (.bytes(bytes), _): data = .embedded(bytes)
            case let (.text(text), _): data = .embedded(Array(text.utf8))
            case let (.none, id?): data = .remote(attachmentID: id)
            case (.none, nil): data = .embedded([])
            }
            result.inlineImages.append(InlineImage(
                contentID: cid, contentType: part.contentType, filename: part.filename,
                size: part.size, partID: part.id, data: data
            ))
        } else {
            result.attachments.append(Attachment(
                partID: part.id, filename: part.filename, contentType: part.contentType, size: part.size,
                disposition: part.disposition, contentID: part.contentID, attachmentID: part.attachmentID
            ))
        }
    }
    result.calendars = calendars.map { part in
        let text: String
        switch part.data {
        case let .text(value): text = value
        case let .bytes(bytes): text = lossyUTF8(bytes)
        case .none: text = ""
        }
        return CalendarPart(partID: part.id, method: part.param("method")?.uppercased(), text: text, filename: part.filename)
    }
    return result
}
