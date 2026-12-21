import Foundation

/// Protection against tracking ("Prevent tracking when viewing messages"). Two layers, independent of whether
/// remote images are allowed:
///
/// 1. content rules (`ContentRules.blockTrackers`) from the hosts and open-pixel paths below;
/// 2. declared pixels (`neutralize`): remote images that declare a width or height of 0 or 1 lose their `src`
///    before WebKit sees them, whatever the URL.
///
/// The list is our own work, written from the open-pixel formats that email platforms document in their own
/// manuals. No third-party list was copied, so there is no licence obligation. It is short on purpose; the
/// declared-pixel rule catches the rest. To add a provider, add a line to `hosts` and a test.
public enum TrackerList {
    /// Domains that only serve tracking: an image on any of them (or a subdomain) is blocked.
    public static let hosts = [
        // Brevo, Intercom, Litmus, Return Path
        "sendibt1.com", "sendibt2.com", "sendibt3.com", "sendibm1.com", "emltrk.com", "litmus.com", "rpmx.net",
        // Personal open trackers (mail extensions)
        "mailtrack.io", "yesware.com", "mailfoogae.appspot.com", "getnotify.com", "bananatag.com", "sidekickopen.com",
    ]

    /// Mailer platforms. They track opens, but senders also host real content images and click-tracked links there, so only
    /// an open pixel on them is blocked (an open-pixel path, or a declared 1x1 image), never a content image.
    public static let mailerHosts = [
        // Mailchimp, Mandrill, SendGrid, Postmark, Mailgun
        "list-manage.com", "mailchimp.com", "mandrillapp.com", "sendgrid.net", "pstmrk.it", "mailgun.org",
        // HubSpot, Klaviyo, Customer.io, Constant Contact, Campaign Monitor, Intercom
        "hubspotemail.net", "hs-sites.com", "klaviyomail.com", "customeriomail.com", "rs6.net", "createsend.com", "intercom-mail.com",
    ]

    /// Path fragments of an open pixel on a mailer host (matched on the lower-cased path).
    public static let mailerPixelPaths = ["/o/", "/open", "pixel", "/e/o/", "/e2t/o/", "/t/o/"]

    /// Path fragments typical of an open pixel, on any server (images only).
    public static let paths = [
        "/track/open", "/tracking/open", "/trk/open", "/wf/open", "/email/open", "/open.gif", "/pixel.gif", "/o.gif",
    ]

    /// Is this URL a known tracker? Same criterion as the content rules (for tests and for the banner).
    public static func isTracker(_ url: String) -> Bool {
        guard let parts = remoteParts(url) else { return false }
        let host = parts.host
        if hosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) { return true }
        if mailerHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            let path = "/" + parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
            if mailerPixelPaths.contains(where: { path.contains($0) }) { return true }
        }
        return paths.contains { parts.path.contains(String($0.dropFirst())) }
    }

    /// Host and path of an `http(s)` or protocol-relative URL, lower-cased; `nil` for anything else.
    static func remoteParts(_ url: String) -> (host: String, path: String)? {
        let cleaned = url.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t")).lowercased()
        let rest: Substring
        if cleaned.hasPrefix("https://") {
            rest = cleaned.dropFirst(8)
        } else if cleaned.hasPrefix("http://") {
            rest = cleaned.dropFirst(7)
        } else if cleaned.hasPrefix("//") {
            rest = cleaned.dropFirst(2)
        } else {
            return nil
        }
        let pieces = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        var host = String(pieces.first ?? "")
        let pathAndQuery = pieces.count > 1 ? String(pieces[1]) : ""
        if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        if let colon = host.firstIndex(of: ":") { host = String(host[..<colon]) }
        let path = pathAndQuery.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? ""
        return host.isEmpty ? nil : (host, path)
    }

    static func isRemote(_ source: String) -> Bool { remoteParts(source) != nil }

    /// Declared 0 or 1 pixel as a dimension (with or without `px`).
    static func isTinyDimension(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        let number = trimmed.hasSuffix("px") ? String(trimmed.dropLast(2)).trimmingCharacters(in: .whitespaces) : trimmed
        return Double(number).map { $0 <= 1 } ?? false
    }

    /// Does this `<img>` tag declare 0 or 1 pixel of width or height (attribute or inline style)?
    static func declaresTinySize(_ tag: String) -> Bool {
        for name in ["width", "height"] {
            if let value = HTMLAttributes.value(of: name, in: tag), isTinyDimension(value) { return true }
        }
        if let style = HTMLAttributes.value(of: "style", in: tag) {
            for declaration in style.split(separator: ";") {
                let pair = declaration.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard pair.count == 2, ["width", "height"].contains(pair[0].lowercased()) else { continue }
                if isTinyDimension(pair[1].replacingOccurrences(of: "!important", with: "")) { return true }
            }
        }
        return false
    }

    /// A transparent 1 pixel GIF (the CSP allows `data:`): what a blocked image becomes.
    static let blankImage = "data:image/gif;base64,R0lGODlhAQABAAAAACw="

    /// Takes the `src` (and `srcset`) off remote images that are trackers: known address or declared pixel. Returns
    /// the new HTML and how many images were neutralised.
    public static func neutralize(_ html: String) -> (html: String, count: Int) {
        var count = 0
        let result = HTMLAttributes.replaceTags(named: "img", in: html) { tag in
            guard let source = HTMLAttributes.value(of: "src", in: tag), isRemote(source),
                  isTracker(source) || declaresTinySize(tag) else { return nil }
            count += 1
            var edited = HTMLAttributes.setting("src", to: blankImage, in: tag)
            edited = HTMLAttributes.removing("srcset", in: edited)
            return edited
        }
        return (result, count)
    }
}
