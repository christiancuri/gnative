import Foundation

/// Whether the message may load remote content.
public enum RemoteContent: Sendable, Hashable {
    case blocked
    /// "Load images": only remote images (still minus the known trackers).
    case imagesAllowed
}

/// Security headers of the responses of the `x-gn` scheme. Pure functions.
///
/// The CSP is one layer; the others are JavaScript off for the page (`allowsContentJavaScript = false`), the
/// content rules that cut `http(s)` at the network (`ContentRules`) and the HTML clean-up of `MessageDocument`.
public enum ContentSecurity {
    /// CSP of a message document: no script, object, frame, form, `<base>` or connection. Images only from our
    /// scheme and `data:`, plus `http(s)` when remote images are allowed. Inline styles stay (mail needs them).
    public static func messageCSP(_ remote: RemoteContent) -> String {
        let images: String = switch remote {
        case .blocked: "img-src \(GNScheme.name): data:"
        case .imagesAllowed: "img-src \(GNScheme.name): data: https: http:"
        }
        return [
            "default-src 'none'",
            images,
            "style-src 'unsafe-inline'",
            "font-src data:",
            "script-src 'none'",
            "object-src 'none'",
            "frame-src 'none'",
            "child-src 'none'",
            "connect-src 'none'",
            "media-src 'none'",
            "manifest-src 'none'",
            "worker-src 'none'",
            "form-action 'none'",
            "base-uri 'none'",
            "frame-ancestors \(GNScheme.name):",
        ].joined(separator: "; ")
    }

    /// CSP of a resource (inline attachment): nothing runs or loads from it even if someone navigates straight to it
    /// (an SVG with `<script>`, for instance).
    public static var resourceCSP: String {
        ["default-src 'none'", "style-src 'unsafe-inline'", "img-src data:", "sandbox"].joined(separator: "; ")
    }

    public static var commonHeaders: [String: String] {
        [
            "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "no-referrer",
            "Cache-Control": "no-store",
            "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=(), usb=(), display-capture=()",
        ]
    }

    /// Sources of one directive of a CSP (`nil` when the directive does not exist).
    static func directive(_ name: String, in csp: String) -> [String]? {
        for part in csp.split(separator: ";") {
            let words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            if words.first == name { return Array(words.dropFirst()) }
        }
        return nil
    }
}
