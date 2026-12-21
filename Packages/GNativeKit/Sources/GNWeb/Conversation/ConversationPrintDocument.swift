import Foundation

/// The conversation as one printable page: subject, then each message with its header, body and attachment names. Images that are not
/// embedded never load (the page's policy allows only `data:`), so printing makes no network request. Quoted text is left out.
public enum ConversationPrintDocument {
    public static func html(_ content: ConversationContent, locale: Locale = Locale(identifier: "en_US_POSIX"), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE, MMM d, yyyy 'at' HH:mm"
        var body = "<h1>\(escape(content.subject))</h1>"
        body += "<p class=\"meta\">\(escape(content.accountName)) · \(content.messages.count) message\(content.messages.count == 1 ? "" : "s")</p>"
        for message in content.messages {
            body += "<section><header>"
            body += "<div class=\"from\"><b>\(escape(message.sender.name.isEmpty ? message.sender.email : message.sender.name))</b> "
            body += "&lt;\(escape(message.sender.email))&gt;</div>"
            let recipients = (message.to + message.cc).map { $0.name.isEmpty ? $0.email : $0.name }
            if !recipients.isEmpty { body += "<div class=\"meta\">to \(escape(recipients.joined(separator: ", ")))</div>" }
            body += "<div class=\"meta\">\(escape(formatter.string(from: message.date)))</div></header>"
            body += "<div class=\"body\">\(bodyHTML(message))</div>"
            if !message.attachments.isEmpty {
                let names = message.attachments.map { "\(escape($0.filename)) (\($0.sizeText))" }.joined(separator: ", ")
                body += "<p class=\"meta\">Attachments: \(names)</p>"
            }
            body += "</section>"
        }
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <style>
        body { font: 13px -apple-system, Helvetica, Arial, sans-serif; color: #111; margin: 0; }
        h1 { font-size: 20px; margin: 0 0 4px; }
        section { border-top: 1px solid #ccc; padding: 12px 0; page-break-inside: auto; }
        .meta { color: #666; font-size: 11px; margin: 2px 0; }
        .body { margin-top: 10px; overflow-wrap: anywhere; }
        .body img { max-width: 100%; height: auto; }
        pre { white-space: pre-wrap; font: inherit; margin: 0; }
        </style></head><body>\(body)</body></html>
        """
    }

    static func bodyHTML(_ message: ConversationMessage) -> String {
        if let html = message.html, !html.isEmpty {
            return CidRewriter.rewrite(html) { id in
                guard let resource = message.inline[id] else { return nil }
                return "data:\(resource.mimeType);base64,\(resource.data.base64EncodedString())"
            }
        }
        return "<pre>\(escape(message.plainText))</pre>"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
