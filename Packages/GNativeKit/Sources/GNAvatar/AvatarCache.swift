import Foundation

/// Disk cache: one image file and one JSON record per address or domain.
///
/// A hit is good for 7 days and a miss for 1 day (so it is not retried right away). Past the deadline the old image is still
/// served until the sync fetches again: better an old photo than initials flickering.
struct AvatarCache: Sendable {
    static let hitTTL: UInt64 = 7 * 24 * 3600
    static let missTTL: UInt64 = 24 * 3600

    struct Record: Codable, Equatable, Sendable {
        /// The address or domain (guards against file name collisions).
        var subject: String
        /// Where the image came from (a contact photo changes when the contact changes it).
        var url: String?
        /// Image file name; nil is a stored failure.
        var file: String?
        /// Seconds since the Unix epoch.
        var at: UInt64

        func isFresh(now: UInt64) -> Bool {
            let ttl = file == nil ? AvatarCache.missTTL : AvatarCache.hitTTL
            return now.saturatingSubtracting(at) < ttl
        }
    }

    /// A downloaded image: where it came from, its extension and its bytes.
    struct Hit: Sendable {
        var url: String
        var ext: String
        var bytes: Data
    }

    let directory: URL

    /// FNV-1a, 64 bits: a short, stable file name.
    static func fnv(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0100_0000_01b3 }
    }

    static func stem(_ subject: String) -> String {
        let readable = String(subject.unicodeScalars.prefix(40).map { scalar -> Character in
            let ascii = scalar.isASCII
            let ok = ascii && (CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-")
            return ok ? Character(scalar) : "_"
        })
        let hash = String(fnv(subject), radix: 16)
        return readable + "-" + String(repeating: "0", count: 16 - hash.count) + hash
    }

    private func namespaceDirectory(_ namespace: String) -> URL {
        directory.appendingPathComponent(namespace, isDirectory: true)
    }

    func get(_ namespace: String, _ subject: String) -> Record? {
        let url = namespaceDirectory(namespace).appendingPathComponent(Self.stem(subject) + ".json")
        guard let data = try? Data(contentsOf: url), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.subject == subject else { return nil }
        return record
    }

    /// The record's image file, when it exists.
    func imageURL(_ namespace: String, _ record: Record) -> URL? {
        guard let file = record.file else { return nil }
        let url = namespaceDirectory(namespace).appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func lookupImage(_ namespace: String, _ subject: String) -> URL? {
        get(namespace, subject).flatMap { imageURL(namespace, $0) }
    }

    /// Writes the image and the record (each through an atomic write, so a file is never half written).
    func putHit(_ namespace: String, _ subject: String, _ hit: Hit, now: UInt64) throws {
        let dir = namespaceDirectory(namespace)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = "\(Self.stem(subject)).\(hit.ext)"
        try hit.bytes.write(to: dir.appendingPathComponent(file), options: .atomic)
        let old = get(namespace, subject)
        try putRecord(namespace, Record(subject: subject, url: hit.url, file: file, at: now))
        // New extension: remove the old image.
        if let oldFile = old?.file, oldFile != file {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(oldFile))
        }
    }

    /// Stores a failure. If there already is an image (from before) it is kept and only the date moves, so it is not retried.
    func putMiss(_ namespace: String, _ subject: String, url: String?, now: UInt64) throws {
        try FileManager.default.createDirectory(at: namespaceDirectory(namespace), withIntermediateDirectories: true)
        if var kept = get(namespace, subject), imageURL(namespace, kept) != nil {
            kept.at = now
            try putRecord(namespace, kept)
        } else {
            try putRecord(namespace, Record(subject: subject, url: url, file: nil, at: now))
        }
    }

    private func putRecord(_ namespace: String, _ record: Record) throws {
        let url = namespaceDirectory(namespace).appendingPathComponent(Self.stem(record.subject) + ".json")
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
    }
}

extension UInt64 {
    func saturatingSubtracting(_ other: UInt64) -> UInt64 { self >= other ? self - other : 0 }
}
