import Foundation

/// Addresses and domains: normalization, organizational domain and the list of generic (personal mail) domains.
public enum AvatarDomain {
    /// Splits `local@domain`, lowercased. Only ASCII domains with a dot that do not look like an IP.
    static func splitAddress(_ address: String) -> (local: String, domain: String)? {
        let lowered = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let at = lowered.lastIndex(of: "@") else { return nil }
        let local = String(lowered[..<at])
        let domain = String(lowered[lowered.index(after: at)...])
        guard !local.isEmpty, validHost(domain) else { return nil }
        return (local, domain)
    }

    /// A plausible host name: ASCII labels (letters, digits, `-`), at least one dot, not numeric at the end.
    static func validHost(_ host: String) -> Bool {
        guard host.utf8.count <= 253, host.contains(".") else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let labelsOK = labels.allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.utf8.allSatisfy { isAlphanumeric($0) || $0 == 0x2D }
        }
        // `1.2.3.4` or `localhost.1`: no IPs and no numeric TLD.
        let numericTLD = labels.last.map { $0.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } } ?? true
        return labelsOK && !numericTLD
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    // The system has no public suffix list, so a compact one stands in: country-code TLDs with their usual second levels
    // (`co.uk`, `com.br`) and the best-known private suffixes. A domain under an unknown multi-label suffix resolves to a
    // broader organizational domain, which only makes the favicon lookup fall on that suffix (and fail), never on a stranger's domain.
    private static let secondLevels: Set<String> = [
        "co", "com", "org", "net", "gov", "edu", "ac", "or", "ne", "go", "gob", "mil", "nom", "ltd", "plc", "sch", "id", "web",
    ]
    private static let privateSuffixes: Set<String> = [
        "github.io", "gitlab.io", "blogspot.com", "herokuapp.com", "vercel.app", "netlify.app", "pages.dev", "workers.dev",
        "cloudfront.net", "azurewebsites.net", "appspot.com", "web.app", "firebaseapp.com", "myshopify.com", "wordpress.com",
    ]

    private static func isPublicSuffix(_ labels: ArraySlice<Substring>) -> Bool {
        let joined = labels.joined(separator: ".")
        if privateSuffixes.contains(joined) { return true }
        guard labels.count == 2, let tld = labels.last, tld.utf8.count == 2, let second = labels.first else { return false }
        return secondLevels.contains(String(second))
    }

    /// The organizational domain (`mail.github.com` gives `github.com`, `a.b.co.uk` gives `b.co.uk`).
    static func orgDomain(_ host: String) -> String? {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, !labels.contains(where: \.isEmpty) else { return nil }
        var suffixLength = 1
        for length in [3, 2] where labels.count >= length && isPublicSuffix(labels.suffix(length)) {
            suffixLength = length
            break
        }
        guard labels.count > suffixLength else { return nil }
        return labels.suffix(suffixLength + 1).joined(separator: ".")
    }

    /// `host` is the organizational domain `org` or a subdomain of it.
    static func within(_ host: String, org: String) -> Bool {
        var host = host.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return host == org || host.hasSuffix("." + org)
    }

    private static let genericDomains: Set<String> = [
        "gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com", "ymail.com", "rocketmail.com",
        "icloud.com", "me.com", "mac.com", "aol.com", "proton.me", "protonmail.com", "pm.me", "gmx.com", "gmx.net", "gmx.de",
        "mail.com", "zoho.com", "yandex.com", "yandex.ru", "mail.ru", "qq.com", "163.com", "126.com", "fastmail.com", "fastmail.fm",
        "hey.com", "web.de", "t-online.de", "orange.fr", "free.fr", "laposte.net", "libero.it", "uol.com.br", "bol.com.br",
        "terra.com.br", "ig.com.br", "naver.com", "daum.net",
    ]

    /// First labels of providers that exist in many countries (`yahoo.co.uk`, `hotmail.fr`, `outlook.com.br`).
    private static let genericLabels: Set<String> = ["yahoo", "hotmail", "outlook", "live", "gmail", "icloud"]

    /// The organizational domain belongs to a personal mail provider.
    static func isGeneric(org: String) -> Bool {
        genericDomains.contains(org) || org.split(separator: ".").first.map { genericLabels.contains(String($0)) } == true
    }

    /// The domain belongs to a personal mail provider (Gmail, Outlook, iCloud...): no domain logo or icon.
    public static func isGenericDomain(_ domain: String) -> Bool {
        orgDomain(domain.lowercased()).map(isGeneric(org:)) == true
    }
}

/// Automated senders ("no-reply" and similar): the UI shows the neutral icon instead of initials.
public enum AutomatedSender {
    private static let anywhere = ["noreply", "donotreply", "dontreply", "mailerdaemon", "autoreply"]
    private static let prefixes = ["postmaster", "bounce", "notification", "automated", "daemon", "mailer", "unsubscribe"]

    /// True when the local part of `address` is one of the machine mailboxes. Separators and a `+tag` do not matter:
    /// `No-Reply`, `no_reply`, `do.not.reply+abc` and `bounces+123` all count.
    public static func isAutomated(_ address: String) -> Bool {
        guard let (local, _) = AvatarDomain.splitAddress(address) else { return false }
        let compact = String(local.filter { $0 != "-" && $0 != "_" && $0 != "." })
        return anywhere.contains(where: compact.contains) || prefixes.contains(where: compact.hasPrefix)
    }
}
