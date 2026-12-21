import Foundation
import os

// Sender photos and logos.
//
// Resolution order per address: contact photo (People API), then the user's own profile photo, then the domain's BIMI logo, then
// the organizational domain's icon, then nothing (whoever draws uses initials, or the neutral icon for an automated sender).
//
// Privacy:
// - `AvatarResolver.avatar(for:)` only reads the disk cache: it never opens a connection. The sync fetches, by calling
//   `ingestContactPhotos`, `ingestOwnPhoto` and `refreshSenders` with the addresses it just stored. Opening a message
//   generates no traffic, so nobody learns it was read.
// - No third-party service (no Gravatar, no favicon service): only the system DNS, the sender's own domain (and the address its DNS
//   gives for BIMI) and the photo URLs Google delivered. No cookie, referrer or account header is sent.
// - Personal mail domains (`isGenericDomain`) never use a logo or domain icon.
// - `showSenderLogos` (Settings, Privacy) turns BIMI and the domain icon off; contact photos and initials remain.
// - Downloads: https, 3 s, at most 256 KB (64 KB for the BIMI SVG), images only (type checked on the first bytes), no local network
//   address; the domain icon never leaves the organizational domain.
//
// Cache: <dir>/{contact,own,bimi,favicon}/ with a hit valid for 7 days and a miss for 1 day; a domain is shared among senders.

/// Module marker for `GNAvatar`.
public enum GNAvatarModule {
    public static let name = "GNAvatar"
}

/// Where the image came from.
public enum AvatarKind: Equatable, Sendable {
    /// A contact photo (or the user's own profile photo).
    case contact
    /// A BIMI logo (validated SVG).
    case bimi
    /// The organizational domain's icon (PNG, ICO, JPEG, GIF or WebP).
    case favicon
}

/// An image ready on disk.
public struct AvatarImage: Equatable, Sendable {
    public var fileURL: URL
    public var kind: AvatarKind
}

/// Addresses whose image changed: the sync forwards them so the UI redraws.
public struct AvatarsUpdated: Equatable, Sendable {
    /// Lowercased addresses, no repeats.
    public var addresses: [String] = []

    public var isEmpty: Bool { addresses.isEmpty }
}

/// A contact with a photo, as the sync already stores it (`photo_url` of the People API).
public struct ContactPhoto: Equatable, Sendable {
    public var address: String
    public var url: String

    public init(address: String, url: String) {
        self.address = address
        self.url = url
    }
}

/// Resolves and stores photos and logos. Cheap to share: it is a class with immutable state besides one lock.
public final class AvatarResolver: Sendable {
    /// Largest domain icon.
    public static let maxIconBytes = 256 * 1024
    /// Largest contact photo.
    public static let maxPhotoBytes = 512 * 1024
    /// Largest home page read behind `<link rel=icon>`.
    static let maxHomeBytes = 512 * 1024
    /// Simultaneous downloads.
    static let concurrency = 4

    private static let nsContact = "contact"
    private static let nsOwn = "own"
    private static let nsBIMI = "bimi"
    private static let nsFavicon = "favicon"

    private let cache: AvatarCache
    private let dns: any DNSResolving
    private let fetcher: any AvatarFetching
    private let clock: @Sendable () -> UInt64
    private let showLogos = OSAllocatedUnfairLock(initialState: true)

    /// `directory` is `Application Support/gnative/avatars`. The defaults are the production resolver: system DNS and the
    /// URLSession client with the limits above; tests inject fakes and a clock (Unix seconds) to pass the deadlines.
    public init(
        directory: URL,
        dns: any DNSResolving = SystemDNS.system(),
        fetcher: any AvatarFetching = URLSessionFetcher(),
        clock: @escaping @Sendable () -> UInt64 = { UInt64(max(0, Date().timeIntervalSince1970)) }
    ) {
        cache = AvatarCache(directory: directory)
        self.dns = dns
        self.fetcher = fetcher
        self.clock = clock
    }

    /// "Show sender logos" (Settings, Privacy). On by default.
    public var showSenderLogos: Bool {
        get { showLogos.withLock { $0 } }
        set { showLogos.withLock { $0 = newValue } }
    }

    /// The best image already cached for the address, or nil (use initials). **No network**: it reads a few small files and may be
    /// called while drawing the list.
    public func avatar(for address: String) -> AvatarImage? {
        guard let (local, domain) = AvatarDomain.splitAddress(address) else { return nil }
        let key = "\(local)@\(domain)"
        for namespace in [Self.nsContact, Self.nsOwn] {
            if let url = cache.lookupImage(namespace, key) { return AvatarImage(fileURL: url, kind: .contact) }
        }
        guard showSenderLogos, let org = AvatarDomain.orgDomain(domain), !AvatarDomain.isGeneric(org: org) else { return nil }
        if let url = cache.lookupImage(Self.nsBIMI, domain) { return AvatarImage(fileURL: url, kind: .bimi) }
        return cache.lookupImage(Self.nsFavicon, org).map { AvatarImage(fileURL: $0, kind: .favicon) }
    }

    /// Downloads the new or expired contact photos (the URL comes from the People API, already stored by the sync).
    public func ingestContactPhotos(_ photos: [ContactPhoto]) async -> AvatarsUpdated {
        await ingest(Self.nsContact, photos)
    }

    /// Downloads the user's own profile photo (`people/me`), used when the address is the account's.
    public func ingestOwnPhoto(address: String, url: String) async -> AvatarsUpdated {
        await ingest(Self.nsOwn, [ContactPhoto(address: address, url: url)])
    }

    private struct OrgResult: Sendable {
        var org: String
        var bimiChanged: [String]
        var iconChanged: Bool
    }

    /// Fetches BIMI and the domain icon for the senders the sync just stored (only what is missing or expired; repeated domains
    /// are one lookup). With the logos option off it does nothing.
    public func refreshSenders(_ addresses: [String]) async -> AvatarsUpdated {
        guard showSenderLogos else { return AvatarsUpdated() }
        // org -> sender domains, only from valid, non-generic addresses.
        var orgs: [(org: String, domains: [String])] = []
        var watched: Set<String> = []
        for address in addresses {
            guard let (local, domain) = AvatarDomain.splitAddress(address), let org = AvatarDomain.orgDomain(domain),
                  !AvatarDomain.isGeneric(org: org) else { continue }
            watched.insert("\(local)@\(domain)")
            if let index = orgs.firstIndex(where: { $0.org == org }) {
                if !orgs[index].domains.contains(domain) { orgs[index].domains.append(domain) }
            } else {
                orgs.append((org, [domain]))
            }
        }
        let sorted = watched.sorted()
        let before = sorted.map { avatar(for: $0) }
        let results = await Self.boundedMap(orgs, limit: Self.concurrency) { entry in
            var allHaveBIMI = true
            var bimiChanged: [String] = []
            for domain in entry.domains {
                let (has, changed) = await self.ensureBIMI(domain: domain, org: entry.org)
                allHaveBIMI = allHaveBIMI && has
                if changed { bimiChanged.append(domain) }
            }
            let iconChanged = allHaveBIMI ? false : await self.ensureFavicon(org: entry.org)
            return OrgResult(org: entry.org, bimiChanged: bimiChanged, iconChanged: iconChanged)
        }
        var changed: [String] = []
        for (address, previous) in zip(sorted, before) {
            let now = avatar(for: address)
            if now != previous {
                changed.append(address)
                continue
            }
            // Same path, new content.
            guard let (_, domain) = AvatarDomain.splitAddress(address) else { continue }
            let org = AvatarDomain.orgDomain(domain)
            let sameContentChanged = results.contains { result in
                switch now?.kind {
                case .bimi: result.bimiChanged.contains(domain)
                case .favicon: result.iconChanged && result.org == org
                default: false
                }
            }
            if sameContentChanged { changed.append(address) }
        }
        return AvatarsUpdated(addresses: changed)
    }

    // MARK: - Internals

    /// Maps `items` with at most `limit` tasks at once; the result order is the completion order.
    static func boundedMap<T: Sendable, R: Sendable>(
        _ items: [T], limit: Int, _ work: @escaping @Sendable (T) async -> R
    ) async -> [R] {
        await withTaskGroup(of: R.self) { group in
            var results: [R] = []
            var iterator = items.makeIterator()
            var running = 0
            while running < limit, let item = iterator.next() {
                group.addTask { await work(item) }
                running += 1
            }
            while let result = await group.next() {
                results.append(result)
                if let item = iterator.next() { group.addTask { await work(item) } }
            }
            return results
        }
    }

    private func ingest(_ namespace: String, _ photos: [ContactPhoto]) async -> AvatarsUpdated {
        let changed = await Self.boundedMap(photos, limit: Self.concurrency) { photo in
            await self.ingestOne(namespace, photo)
        }
        return AvatarsUpdated(addresses: Set(changed.compactMap { $0 }).sorted())
    }

    /// The address if the image on disk changed.
    private func ingestOne(_ namespace: String, _ photo: ContactPhoto) async -> String? {
        guard let (local, domain) = AvatarDomain.splitAddress(photo.address) else { return nil }
        let key = "\(local)@\(domain)"
        let now = clock()
        let known = cache.get(namespace, key)
        if let known, known.isFresh(now: now), known.url == photo.url { return nil }
        let old = known.flatMap { cache.imageURL(namespace, $0) }.flatMap { try? Data(contentsOf: $0) }
        var image: (Data, String)?
        if let url = URL(string: photo.url) { image = await fetchImage(url, max: Self.maxPhotoBytes, scope: .anyHTTPS) }
        guard let (bytes, ext) = image else {
            try? cache.putMiss(namespace, key, url: photo.url, now: now)
            return nil
        }
        guard (try? cache.putHit(namespace, key, .init(url: photo.url, ext: ext, bytes: bytes), now: now)) != nil else { return nil }
        return old == bytes ? nil : key
    }

    /// Downloads and checks it is an image (from the first bytes, not from `Content-Type`).
    private func fetchImage(_ url: URL, max: Int, scope: FetchScope) async -> (Data, String)? {
        guard let fetched = try? await fetcher.get(url, maxBytes: max, scope: scope), let ext = ImageSniffer.extensionFor(fetched.body) else {
            return nil
        }
        return (fetched.body, ext)
    }

    /// Stores a hit; true if the content on disk changed (a new image, or one different from before).
    private func storeHit(_ namespace: String, _ subject: String, url: URL, ext: String, bytes: Data) -> Bool {
        let old = cache.lookupImage(namespace, subject).flatMap { try? Data(contentsOf: $0) }
        let written = (try? cache.putHit(namespace, subject, .init(url: url.absoluteString, ext: ext, bytes: bytes), now: clock())) != nil
        return written && old != bytes
    }

    /// Is the domain's BIMI logo cached (or did it just get in)? Respects the cache deadline. Returns (has a logo, it changed now).
    private func ensureBIMI(domain: String, org: String) async -> (has: Bool, changed: Bool) {
        let now = clock()
        if let record = cache.get(Self.nsBIMI, domain), record.isFresh(now: now) {
            return (cache.imageURL(Self.nsBIMI, record) != nil, false)
        }
        if let (url, svg) = await lookupBIMI(domain: domain, org: org) {
            return (true, storeHit(Self.nsBIMI, domain, url: url, ext: "svg", bytes: svg))
        }
        try? cache.putMiss(Self.nsBIMI, domain, url: nil, now: now)
        return (cache.lookupImage(Self.nsBIMI, domain) != nil, false)
    }

    /// `default._bimi.<domain>` and, failing that, `default._bimi.<organizational domain>`.
    private func lookupBIMI(domain: String, org: String) async -> (URL, Data)? {
        for name in org == domain ? [domain] : [domain, org] {
            guard let txts = try? await dns.txt("default._bimi.\(name)"), let url = BIMI.findLogoURL(txts) else { continue }
            // The address comes from the sender's own DNS: any https host, with the SVG limit.
            guard let fetched = try? await fetcher.get(url, maxBytes: BIMI.maxSVGBytes, scope: .anyHTTPS),
                  BIMI.validateSVG(fetched.body) else { continue }
            return (url, fetched.body)
        }
        return nil
    }

    /// Did the domain icon change now?
    private func ensureFavicon(org: String) async -> Bool {
        let now = clock()
        if let record = cache.get(Self.nsFavicon, org), record.isFresh(now: now) { return false }
        guard let (url, bytes, ext) = await lookupFavicon(org: org) else {
            try? cache.putMiss(Self.nsFavicon, org, url: nil, now: now)
            return false
        }
        return storeHit(Self.nsFavicon, org, url: url, ext: ext, bytes: bytes)
    }

    /// `/apple-touch-icon.png`, `/favicon.ico` and the home page's `<link rel=icon>`, always inside the domain.
    private func lookupFavicon(org: String) async -> (URL, Data, String)? {
        let scope = FetchScope.sameOrg(org)
        guard let base = URL(string: "https://\(org)/") else { return nil }
        for path in ["apple-touch-icon.png", "favicon.ico"] {
            guard let url = URL(string: path, relativeTo: base)?.absoluteURL else { return nil }
            if let (bytes, ext) = await fetchImage(url, max: Self.maxIconBytes, scope: scope) { return (url, bytes, ext) }
        }
        guard let home = try? await fetcher.get(base, maxBytes: Self.maxHomeBytes, scope: scope) else { return nil }
        let html = String(bytes: home.body, encoding: .utf8) ?? String(home.body.map { Character(UnicodeScalar($0)) })
        for href in Favicon.iconLinks(html).prefix(5) {
            guard let url = URL(string: href, relativeTo: home.finalURL)?.absoluteURL,
                  url.scheme == "https", let host = url.host(percentEncoded: false), AvatarDomain.within(host, org: org) else { continue }
            if let (bytes, ext) = await fetchImage(url, max: Self.maxIconBytes, scope: scope) { return (url, bytes, ext) }
        }
        return nil
    }
}
