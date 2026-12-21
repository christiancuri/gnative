import Foundation

/// What a download may return.
public struct Fetched: Sendable {
    public var body: Data
    public var contentType: String?
    /// The URL after redirects (to resolve relative `href`s).
    public var finalURL: URL

    public init(body: Data, contentType: String? = nil, finalURL: URL) {
        self.body = body
        self.contentType = contentType
        self.finalURL = finalURL
    }
}

/// Why a download failed (never carries the URL or the body).
public enum FetchError: Error, Equatable, Sendable {
    case insecure
    case hostNotAllowed
    case tooLarge
    case status
    case network
    case timeout
    case redirect
}

/// How far a request (and its redirects) may go.
public enum FetchScope: Equatable, Sendable {
    /// Only the given organizational domain and its subdomains (the sender's domain icon).
    case sameOrg(String)
    /// Any https host (a People API contact photo; a logo pointed to by the sender's own DNS).
    case anyHTTPS

    func allows(_ host: String) -> Bool {
        switch self {
        case let .sameOrg(org): AvatarDomain.within(host, org: org)
        case .anyHTTPS: true
        }
    }
}

/// Downloads a URL with a size limit.
public protocol AvatarFetching: Sendable {
    func get(_ url: URL, maxBytes: Int, scope: FetchScope) async throws(FetchError) -> Fetched
}

/// The real client, on URLSession: https only, short deadline, size limit, redirects followed by hand (inside the scope) and
/// no local network address.
public struct URLSessionFetcher: AvatarFetching {
    /// Total deadline of each download.
    public static let defaultTimeout: Duration = .seconds(3)
    private static let maxRedirects = 3

    private let session: URLSession
    private let timeout: Duration
    private let allowInsecure: Bool

    /// Production client: no cookies, no cache, no credentials; https only.
    public init(timeout: Duration = URLSessionFetcher.defaultTimeout) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.httpAdditionalHeaders = ["User-Agent": "gnative"]
        self.init(session: URLSession(configuration: configuration), timeout: timeout, allowInsecure: false)
    }

    /// For tests: a session with a stub `URLProtocol`; `allowInsecure` accepts `http` and skips the local address checks.
    init(session: URLSession, timeout: Duration, allowInsecure: Bool) {
        self.session = session
        self.timeout = timeout
        self.allowInsecure = allowInsecure
    }

    public func get(_ url: URL, maxBytes: Int, scope: FetchScope) async throws(FetchError) -> Fetched {
        let limit = timeout
        do {
            return try await withThrowingTaskGroup(of: Fetched.self) { group in
                group.addTask { try await run(url, maxBytes: maxBytes, scope: scope) }
                group.addTask {
                    try await Task.sleep(for: limit)
                    throw FetchError.timeout
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw FetchError.network }
                return first
            }
        } catch let error as FetchError {
            throw error
        } catch {
            throw .network
        }
    }

    private func check(_ url: URL, _ scope: FetchScope) async throws(FetchError) {
        let scheme = url.scheme?.lowercased()
        guard scheme == "https" || (allowInsecure && scheme == "http") else { throw .insecure }
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { throw .hostNotAllowed }
        if !allowInsecure {
            // No IP literals; a name must resolve only to public addresses (a malicious sender cannot aim its domain at the user's LAN).
            if IPAddressCheck.isLiteral(host) { throw .hostNotAllowed }
        }
        guard scope.allows(host) else { throw .hostNotAllowed }
        if !allowInsecure, !(await IPAddressCheck.resolvesOnlyToPublicAddresses(host)) { throw .hostNotAllowed }
    }

    private func run(_ start: URL, maxBytes: Int, scope: FetchScope) async throws(FetchError) -> Fetched {
        var url = start
        for _ in 0...Self.maxRedirects {
            try await check(url, scope)
            var request = URLRequest(url: url)
            request.httpShouldHandleCookies = false
            let bytes: URLSession.AsyncBytes
            let response: URLResponse
            do {
                (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
            } catch let error as URLError where error.code == .timedOut {
                throw .timeout
            } catch {
                throw .network
            }
            guard let http = response as? HTTPURLResponse else { throw .network }
            if (300..<400).contains(http.statusCode) {
                guard let location = http.value(forHTTPHeaderField: "Location"),
                      let next = URL(string: location, relativeTo: url)?.absoluteURL else { throw .redirect }
                url = next
                continue
            }
            guard http.statusCode == 200 else { throw .status }
            if response.expectedContentLength > Int64(maxBytes) { throw .tooLarge }
            var body = Data()
            do {
                for try await byte in bytes {
                    body.append(byte)
                    if body.count > maxBytes { throw FetchError.tooLarge }
                }
            } catch let error as FetchError {
                throw error
            } catch {
                throw .network
            }
            return Fetched(body: body, contentType: http.value(forHTTPHeaderField: "Content-Type"), finalURL: url)
        }
        throw .redirect
    }

    /// Redirects are followed by hand, to check the scope of each hop.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}

/// Public/private address checks.
enum IPAddressCheck {
    static func isLiteral(_ host: String) -> Bool {
        host.hasPrefix("[") || host.contains(":") || parseIPv4(host) != nil
    }

    private static func parseIPv4(_ text: String) -> [UInt8]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let octets = parts.compactMap { UInt8($0) }
        return octets.count == 4 ? octets : nil
    }

    /// A routable address on the public internet.
    static func isPublic(ipv4 o: [UInt8]) -> Bool {
        guard o.count == 4 else { return false }
        if o[0] == 0 || o[0] == 10 || o[0] == 127 || o[0] >= 224 { return false }
        if o[0] == 169 && o[1] == 254 { return false }
        if o[0] == 172 && (16..<32).contains(o[1]) { return false }
        if o[0] == 192 && o[1] == 168 { return false }
        if o[0] == 100 && (64..<128).contains(o[1]) { return false }
        if o[0] == 192 && o[1] == 0 && o[2] == 0 { return false }
        if o[0] == 198 && (o[1] == 18 || o[1] == 19) { return false }
        return true
    }

    static func isPublic(ipv6 b: [UInt8]) -> Bool {
        guard b.count == 16 else { return false }
        if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xFF, b[11] == 0xFF { return isPublic(ipv4: Array(b[12..<16])) }
        if b.allSatisfy({ $0 == 0 }) || (b[0..<15].allSatisfy { $0 == 0 } && b[15] == 1) { return false }
        if b[0] == 0xFF { return false }
        if b[0] & 0xFE == 0xFC { return false }
        if b[0] == 0xFE && b[1] & 0xC0 == 0x80 { return false }
        if b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0D && b[3] == 0xB8 { return false }
        return true
    }

    /// Public or private, from an IP literal in text form; nil when it is not an IP.
    static func isPublic(literal text: String) -> Bool? {
        if let v4 = parseIPv4(text) { return isPublic(ipv4: v4) }
        var address = in6_addr()
        let bare = text.hasPrefix("[") ? String(text.dropFirst().dropLast()) : text
        guard inet_pton(AF_INET6, bare, &address) == 1 else { return nil }
        let bytes = withUnsafeBytes(of: &address) { Array($0) }
        return isPublic(ipv6: bytes)
    }

    /// Resolves `host` with the system resolver; true only if it has addresses and all of them are public.
    static func resolvesOnlyToPublicAddresses(_ host: String) async -> Bool {
        await Task.detached { () -> Bool in
            var hints = addrinfo()
            hints.ai_socktype = SOCK_STREAM
            var result: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { return false }
            defer { freeaddrinfo(result) }
            var cursor: UnsafeMutablePointer<addrinfo>? = first
            var any = false
            while let entry = cursor {
                any = true
                guard let sockaddr = entry.pointee.ai_addr else { return false }
                if entry.pointee.ai_family == AF_INET {
                    let ok = sockaddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
                        withUnsafeBytes(of: pointer.pointee.sin_addr) { isPublic(ipv4: Array($0)) }
                    }
                    if !ok { return false }
                } else if entry.pointee.ai_family == AF_INET6 {
                    let ok = sockaddr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { pointer in
                        withUnsafeBytes(of: pointer.pointee.sin6_addr) { isPublic(ipv6: Array($0)) }
                    }
                    if !ok { return false }
                }
                cursor = entry.pointee.ai_next
            }
            return any
        }.value
    }
}

/// The type of an image from its first bytes, with the extension of the cached file. Does not trust `Content-Type`.
enum ImageSniffer {
    static func extensionFor(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        func starts(_ prefix: [UInt8]) -> Bool { bytes.starts(with: prefix) }
        if starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "png" }
        if starts([0xFF, 0xD8, 0xFF]) { return "jpg" }
        if starts(Array("GIF87a".utf8)) || starts(Array("GIF89a".utf8)) { return "gif" }
        if data.count > 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) { return "webp" }
        if starts([0, 0, 1, 0]), data.count > 6 { return "ico" }
        return nil
    }
}
