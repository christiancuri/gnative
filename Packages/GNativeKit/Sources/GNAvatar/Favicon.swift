import Foundation

/// Icon candidates of a page: the `<link rel="...icon...">` of the home page.
enum Favicon {
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (byte >= 0x09 && byte <= 0x0D) }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(bytes: bytes, encoding: .utf8) ?? String(bytes.map { Character(UnicodeScalar($0)) })
    }

    /// `href` of the `<link>` whose `rel` contains `icon`, with `apple-touch-icon` first (it is the biggest).
    static func iconLinks(_ html: String) -> [String] {
        let bytes = Array(html.utf8)
        let lower = bytes.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 32 : $0 }
        let needle = Array("<link".utf8)
        var touch: [String] = []
        var plain: [String] = []
        var index = 0
        while index + needle.count < lower.count {
            guard lower[index..<(index + needle.count)].elementsEqual(needle) else {
                index += 1
                continue
            }
            let after = lower[index + needle.count]
            // `<linkfoo` is not `<link`.
            guard isSpace(after) || after == 0x2F else {
                index += 1
                continue
            }
            guard let end = lower[index...].firstIndex(of: 0x3E) else { break }
            let attrs = attributes(bytes[(index + needle.count)..<end])
            index = end
            guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !href.isEmpty, rel.split(whereSeparator: \.isWhitespace).contains(where: { $0.contains("icon") }) else { continue }
            if rel.contains("apple-touch-icon") {
                touch.append(href)
            } else if !rel.contains("mask-icon") {
                plain.append(href)
            }
        }
        return touch + plain
    }

    /// name=value pairs of a tag (single, double or no quotes); names lowercased; the first occurrence of a name wins.
    static func attributes(_ tag: ArraySlice<UInt8>) -> [String: String] {
        let bytes = Array(tag)
        var out: [String: String] = [:]
        var index = 0
        while index < bytes.count {
            while index < bytes.count, isSpace(bytes[index]) || bytes[index] == 0x2F { index += 1 }
            let nameStart = index
            while index < bytes.count, !isSpace(bytes[index]), bytes[index] != 0x3D, bytes[index] != 0x2F { index += 1 }
            let name = text(bytes[nameStart..<index]).lowercased()
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == 0x3D else {
                if name.isEmpty { index += 1 }
                continue
            }
            index += 1
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            let value: String
            if index < bytes.count, bytes[index] == 0x22 || bytes[index] == 0x27 {
                let quote = bytes[index]
                index += 1
                let valueStart = index
                while index < bytes.count, bytes[index] != quote { index += 1 }
                value = text(bytes[valueStart..<index])
                index += 1
            } else {
                let valueStart = index
                while index < bytes.count, !isSpace(bytes[index]) { index += 1 }
                value = text(bytes[valueStart..<index])
            }
            if !name.isEmpty, out[name] == nil { out[name] = value }
        }
        return out
    }
}
