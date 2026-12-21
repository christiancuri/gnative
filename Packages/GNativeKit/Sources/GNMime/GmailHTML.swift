import Foundation

/// Where the signature goes relative to the quoted text.
public enum SignaturePlacement: Equatable, Sendable {
    case afterQuote
    case beforeQuote
}

public struct Signature: Equatable, Sendable {
    public var html: String
    public var text: String?
    public var placement: SignaturePlacement
    /// The `-- ` line before the signature.
    public var dashes: Bool

    /// After the quote, with the `-- ` line (Gmail's default).
    public init(html: String) {
        self.html = html
        text = nil
        placement = .afterQuote
        dashes = true
    }

    /// Before the quote and without the `-- ` line.
    public static func beforeQuote(html: String) -> Signature {
        var signature = Signature(html: html)
        signature.placement = .beforeQuote
        signature.dashes = false
        return signature
    }
}

/// Gmail's HTML for quotes, forwards and signatures; the markup is the same so other clients fold the quote.
public enum GmailHTML {
    public static let quoteStyle = "margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex"
    public static let forwardBanner = "---------- Forwarded message ---------"

    /// `Name &lt;<a href="mailto:x">x</a>&gt;`, or only the `&lt;...&gt;` part when there is no name.
    public static func mailbox(_ mailbox: Mailbox) -> String {
        let link = "&lt;<a href=\"mailto:\(HTMLText.escapeAttribute(mailbox.address))\">\(HTMLText.escapeText(mailbox.address))</a>&gt;"
        guard let name = mailbox.name else { return link }
        return "\(HTMLText.escapeText(name)) \(link)"
    }

    public static func attribution(date: String?, from: Mailbox) -> String {
        guard let date else { return "\(mailbox(from)) wrote:" }
        return "On \(HTMLText.escapeText(date)), \(mailbox(from)) wrote:"
    }

    public static func quoteBlock(attribution: String, quoted: String) -> String {
        "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">\(attribution)<br></div>"
            + "<blockquote class=\"gmail_quote\" style=\"\(quoteStyle)\">\(quoted)</blockquote></div>"
    }

    public struct ForwardHeader: Sendable {
        public var from: Mailbox?
        public var date: String?
        public var subject: String
        public var to: [Mailbox]
        public var cc: [Mailbox]

        public init(from: Mailbox?, date: String?, subject: String, to: [Mailbox], cc: [Mailbox]) {
            self.from = from
            self.date = date
            self.subject = subject
            self.to = to
            self.cc = cc
        }
    }

    private static func mailboxList(_ list: [Mailbox]) -> String {
        list.map { "<span dir=\"auto\">\(mailbox($0))</span>" }.joined(separator: ", ")
    }

    /// The banner, the original headers and the original content, without a blockquote.
    public static func forwardBlock(_ header: ForwardHeader, original: String) -> String {
        var lines = "\(forwardBanner)<br>"
        if let from = header.from {
            let who: String
            if let name = from.name {
                who = "<strong class=\"gmail_sendername\" dir=\"auto\">\(HTMLText.escapeText(name))</strong> "
                    + "<span dir=\"auto\">&lt;<a href=\"mailto:\(HTMLText.escapeAttribute(from.address))\">"
                    + "\(HTMLText.escapeText(from.address))</a>&gt;</span>"
            } else {
                who = "<span dir=\"auto\">\(mailbox(from))</span>"
            }
            lines += "From: \(who)<br>"
        }
        if let date = header.date { lines += "Date: \(HTMLText.escapeText(date))<br>" }
        lines += "Subject: \(HTMLText.escapeText(header.subject))<br>"
        if !header.to.isEmpty { lines += "To: \(mailboxList(header.to))<br>" }
        if !header.cc.isEmpty { lines += "Cc: \(mailboxList(header.cc))<br>" }
        return "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">\(lines)</div><br><br>\(original)</div>"
    }

    public static func signatureBlock(_ signature: Signature) -> String {
        let block = "<div dir=\"ltr\" class=\"gmail_signature\" data-smartmail=\"gmail_signature\">\(signature.html)</div>"
        guard signature.dashes else { return block }
        return "<div><br></div><span class=\"gmail_signature_prefix\">-- </span><br>\(block)"
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// `5 Dec 2025 at 07:05:00` in the zone `utcOffsetSeconds` (the user's, not the sender's): no zero on the day, English month,
    /// 24 hours with seconds, no weekday. Out-of-range dates are clamped to years 1 to 9999.
    public static func formatQuoteDate(unix: Int64, utcOffsetSeconds: Int32) -> String {
        let (sum, overflow) = unix.addingReportingOverflow(Int64(utcOffsetSeconds))
        var local = overflow ? (unix < 0 ? Int64.min : Int64.max) : sum
        local = min(max(local, -62_135_596_800), 253_402_300_799)
        let days = Int(local.floorDivided(by: 86_400))
        let seconds = Int(local - Int64(days) * 86_400)
        let civil = HeaderCodec.civilFromDays(days)
        return String(
            format: "%d %@ %d at %02d:%02d:%02d",
            civil.day, months[civil.month - 1], civil.year, seconds / 3_600, seconds % 3_600 / 60, seconds % 60
        )
    }
}

extension Int64 {
    func floorDivided(by divisor: Int64) -> Int64 {
        let quotient = self / divisor
        return (self % divisor != 0 && (self < 0) != (divisor < 0)) ? quotient - 1 : quotient
    }
}
