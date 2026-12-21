import Foundation

/// BIMI: reading the TXT record and validating the SVG before it reaches WebKit.
enum BIMI {
    /// The spec says 32 KB; up to 64 KB is accepted.
    static let maxSVGBytes = 64 * 1024

    /// The `l=` URL of a `v=BIMI1` record. https only; an empty `l=` (the domain declines BIMI) gives nil.
    static func parseRecord(_ txt: String) -> URL? {
        var versionOK = false
        var logo: String?
        for part in txt.split(separator: ";", omittingEmptySubsequences: false) {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let key = part[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = part[part.index(after: equals)...]
            switch key {
            case "v": versionOK = value.trimmingCharacters(in: .whitespaces).lowercased() == "bimi1"
            // The field may someday list several comma-separated URLs.
            case "l": logo = value.split(separator: ",", omittingEmptySubsequences: false).first.map { $0.trimmingCharacters(in: .whitespaces) }
            default: break
            }
        }
        guard let logo, !logo.isEmpty, let url = URL(string: logo) else { return nil }
        return versionOK && url.scheme?.lowercased() == "https" && url.host?.isEmpty == false ? url : nil
    }

    /// The first valid BIMI record among the TXT of `default._bimi.<domain>`.
    static func findLogoURL(_ txts: [String]) -> URL? {
        txts.lazy.compactMap(parseRecord).first
    }

    private static let banned = [
        "<script", "<foreignobject", "<image", "<iframe", "<object", "<embed", "<audio", "<video", "<animate", "<!entity",
        "javascript:", "<html", "@import", "url(http",
    ]

    /// The SVG is a static, harmless document: no script, animation, external object or network reference (SVG Tiny PS, which
    /// BIMI requires, allows none of it). WebKit shows it inside an `<img>`, where scripts do not run, but whatever should not be
    /// there is refused anyway.
    static func validateSVG(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= maxSVGBytes, let text = String(bytes: data, encoding: .utf8) else { return false }
        var lower = text.lowercased()
        if lower.hasPrefix("\u{feff}") { lower.removeFirst() }
        lower = String(lower.drop { $0.isWhitespace })
        let startsOK = ["<?xml", "<svg", "<!--", "<!doctype svg"].contains(where: lower.hasPrefix)
        guard startsOK, lower.contains("<svg") else { return false }
        if banned.contains(where: lower.contains) || hasTag(lower, "set") || hasTag(lower, "a") { return false }
        let bytes = Array(lower.utf8)
        return !hasEventAttribute(bytes) && !hasExternalHref(bytes)
    }

    private static func positions(of needle: String, in bytes: [UInt8]) -> [Int] {
        let pattern = Array(needle.utf8)
        guard bytes.count >= pattern.count else { return [] }
        var found: [Int] = []
        var index = 0
        while index <= bytes.count - pattern.count {
            if bytes[index] == pattern[0], bytes[index..<(index + pattern.count)].elementsEqual(pattern) {
                found.append(index)
                index += pattern.count
            } else {
                index += 1
            }
        }
        return found
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (byte >= 0x09 && byte <= 0x0D) }

    /// `<name` followed by space, `/` or `>`.
    private static func hasTag(_ lower: String, _ name: String) -> Bool {
        let bytes = Array(lower.utf8)
        let length = name.utf8.count + 1
        return positions(of: "<" + name, in: bytes).contains { start in
            guard start + length < bytes.count else { return false }
            let next = bytes[start + length]
            return isSpace(next) || next == 0x2F || next == 0x3E
        }
    }

    /// `onload=`, `onclick=` and the like.
    private static func hasEventAttribute(_ bytes: [UInt8]) -> Bool {
        positions(of: "on", in: bytes).contains { start in
            guard start > 0, isSpace(bytes[start - 1]) else { return false }
            var end = start + 2
            while end < bytes.count, bytes[end] >= 0x61, bytes[end] <= 0x7A { end += 1 }
            guard end > start + 2 else { return false }
            while end < bytes.count, isSpace(bytes[end]) { end += 1 }
            return end < bytes.count && bytes[end] == 0x3D
        }
    }

    /// `href`/`xlink:href` that does not point inside the document itself (`#id`).
    private static func hasExternalHref(_ bytes: [UInt8]) -> Bool {
        positions(of: "href", in: bytes).contains { start in
            var index = start + 4
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == 0x3D else { return false }
            index += 1
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            while index < bytes.count, bytes[index] == 0x22 || bytes[index] == 0x27 { index += 1 }
            return index >= bytes.count || bytes[index] != 0x23
        }
    }
}
