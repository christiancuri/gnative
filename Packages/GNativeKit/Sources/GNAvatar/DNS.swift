import Foundation
import Network
import os

/// Failure to query DNS (distinct from "does not exist", which is an empty list).
public enum DNSError: Error, Equatable, Sendable {
    /// No server configured, no answer in time, or an invalid answer.
    case failed
}

/// Resolves TXT records.
public protocol DNSResolving: Sendable {
    /// The TXT records of `name` (the strings of each record joined). A missing name or no TXT gives an empty list.
    func txt(_ name: String) async throws(DNSError) -> [String]
}

/// A DNS server (IP literal and port).
public struct DNSServer: Equatable, Sendable {
    public var host: String
    public var port: UInt16

    public init(host: String, port: UInt16 = 53) {
        self.host = host
        self.port = port
    }
}

/// One query/answer exchange with a server, over UDP or TCP. Injectable so the logic is testable without sockets.
public protocol DNSTransport: Sendable {
    /// Sends `query` (without the TCP length prefix) and returns the answer (without it either).
    func exchange(_ query: [UInt8], with server: DNSServer, tcp: Bool) async throws(DNSError) -> [UInt8]
}

/// The system resolver: queries the servers macOS already uses (`/etc/resolv.conf`); no third-party DNS. UDP with fallback to TCP.
public struct SystemDNS: DNSResolving {
    private let servers: [DNSServer]
    private let timeout: Duration
    private let transport: any DNSTransport

    public init(servers: [DNSServer], timeout: Duration = .seconds(3), transport: any DNSTransport = NetworkDNSTransport()) {
        self.servers = servers
        self.timeout = timeout
        self.transport = transport
    }

    /// Servers from `/etc/resolv.conf`.
    public static func system(timeout: Duration = .seconds(3)) -> SystemDNS {
        let text = (try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8)) ?? ""
        return SystemDNS(servers: DNSWire.parseResolvConf(text), timeout: timeout)
    }

    public func txt(_ name: String) async throws(DNSError) -> [String] {
        for server in servers {
            if let txts = try? await query(server, name) { return txts }
        }
        throw .failed
    }

    private func query(_ server: DNSServer, _ name: String) async throws(DNSError) -> [String] {
        let id = UInt16.random(in: .min ... .max)
        guard let query = DNSWire.buildQuery(id: id, name: name) else { throw .failed }
        let transport = transport
        guard let udp = await withDeadline({ try? await transport.exchange(query, with: server, tcp: false) }),
              let parsed = DNSWire.parseResponse(udp, id: id) else { throw .failed }
        guard parsed.truncated else { return parsed.txts }
        guard let tcp = await withDeadline({ try? await transport.exchange(query, with: server, tcp: true) }),
              let full = DNSWire.parseResponse(tcp, id: id) else { throw .failed }
        return full.txts
    }

    /// The result of `work`, or nil if it fails or does not finish within the timeout.
    private func withDeadline(_ work: @escaping @Sendable () async -> [UInt8]?) async -> [UInt8]? {
        let limit = timeout
        return await withTaskGroup(of: [UInt8]?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next().flatMap { $0 }
        }
    }
}

/// DNS wire format (RFC 1035), only what a TXT lookup needs.
public enum DNSWire {
    public struct Parsed: Equatable, Sendable {
        public var truncated: Bool
        public var txts: [String]
    }

    /// The `nameserver <ip>` lines (port 53). Scoped IPv6 (`fe80::1%en0`) is ignored.
    public static func parseResolvConf(_ text: String) -> [DNSServer] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count >= 2, words[0] == "nameserver" else { return nil }
            let host = String(words[1])
            guard !host.contains("%"), IPv4Address(host) != nil || IPv6Address(host) != nil else { return nil }
            return DNSServer(host: host)
        }
    }

    /// A TXT query (recursion desired) for `name`.
    public static func buildQuery(id: UInt16, name: String) -> [UInt8]? {
        var out: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        var trimmed = Substring(name)
        while trimmed.hasSuffix(".") { trimmed = trimmed.dropLast() }
        for label in trimmed.split(separator: ".", omittingEmptySubsequences: false) {
            let bytes = Array(label.utf8)
            guard (1...63).contains(bytes.count) else { return nil }
            out.append(UInt8(bytes.count))
            out.append(contentsOf: bytes)
        }
        out.append(0)
        out.append(contentsOf: [0, 16, 0, 1])
        return out
    }

    private static func u16(_ buf: [UInt8], _ pos: Int) -> Int? {
        guard pos >= 0, pos + 1 < buf.count else { return nil }
        return Int(buf[pos]) << 8 | Int(buf[pos + 1])
    }

    /// Skips a name (with compression pointers) and returns the next position.
    private static func skipName(_ buf: [UInt8], _ start: Int) -> Int? {
        var pos = start
        while true {
            guard pos < buf.count else { return nil }
            let length = Int(buf[pos])
            if length == 0 { return pos + 1 }
            if length & 0xC0 == 0xC0 {
                return pos + 1 < buf.count ? pos + 2 : nil
            }
            pos += 1 + length
        }
    }

    /// Reads the answer: checks the `id`, fails on a server error (SERVFAIL and the like) and joins the TXT. NXDOMAIN is empty.
    public static func parseResponse(_ buf: [UInt8], id: UInt16) -> Parsed? {
        guard buf.count >= 12, u16(buf, 0) == Int(id), buf[2] & 0x80 != 0 else { return nil }
        let truncated = buf[2] & 0x02 != 0
        let rcode = buf[3] & 0x0F
        guard rcode == 0 || rcode == 3, let questions = u16(buf, 4), let answers = u16(buf, 6) else { return nil }
        var pos = 12
        for _ in 0..<questions {
            guard let next = skipName(buf, pos) else { return nil }
            pos = next + 4
        }
        var txts: [String] = []
        for _ in 0..<answers {
            guard let next = skipName(buf, pos), let type = u16(buf, next), let rdlen = u16(buf, next + 8) else { return nil }
            pos = next + 10
            guard pos + rdlen <= buf.count else { return nil }
            let rdata = Array(buf[pos..<(pos + rdlen)])
            pos += rdlen
            guard type == 16 else { continue }
            var joined: [UInt8] = []
            var index = 0
            while index < rdata.count {
                let length = Int(rdata[index])
                guard index + 1 + length <= rdata.count else { return nil }
                joined.append(contentsOf: rdata[(index + 1)..<(index + 1 + length)])
                index += 1 + length
            }
            txts.append(String(bytes: joined, encoding: .utf8) ?? String(joined.map { Character(UnicodeScalar($0)) }))
        }
        return Parsed(truncated: truncated, txts: txts)
    }
}

/// The real transport, on Network.framework.
public struct NetworkDNSTransport: DNSTransport {
    public init() {}

    public func exchange(_ query: [UInt8], with server: DNSServer, tcp: Bool) async throws(DNSError) -> [UInt8] {
        guard let port = NWEndpoint.Port(rawValue: server.port) else { throw .failed }
        let connection = NWConnection(host: NWEndpoint.Host(server.host), port: port, using: tcp ? .tcp : .udp)
        let payload: [UInt8] = tcp ? [UInt8(query.count >> 8), UInt8(query.count & 0xFF)] + query : query
        do {
            return try await withTaskCancellationHandler {
                try await Self.run(connection, payload: payload, tcp: tcp)
            } onCancel: {
                connection.cancel()
            }
        } catch {
            connection.cancel()
            throw .failed
        }
    }

    private static func run(_ connection: NWConnection, payload: [UInt8], tcp: Bool) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[UInt8], any Error>) in
            let done = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (Result<[UInt8], any Error>) -> Void = { result in
                let first = done.withLock { state -> Bool in
                    defer { state = true }
                    return !state
                }
                guard first else { return }
                connection.cancel()
                continuation.resume(with: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data(payload), completion: .contentProcessed { error in
                        if let error { finish(.failure(error)) } else { receive(connection, tcp: tcp, finish: finish) }
                    })
                case let .failed(error): finish(.failure(error))
                case .cancelled: finish(.failure(DNSError.failed))
                default: break
                }
            }
            connection.start(queue: .global(qos: .utility))
        }
    }

    private static func receive(_ connection: NWConnection, tcp: Bool, finish: @escaping @Sendable (Result<[UInt8], any Error>) -> Void) {
        let minimum = tcp ? 2 : 1
        connection.receive(minimumIncompleteLength: minimum, maximumLength: 65_535) { data, _, _, error in
            if let error { return finish(.failure(error)) }
            guard let data, data.count >= minimum else { return finish(.failure(DNSError.failed)) }
            let bytes = [UInt8](data)
            guard tcp else { return finish(.success(bytes)) }
            let length = Int(bytes[0]) << 8 | Int(bytes[1])
            if bytes.count - 2 >= length { return finish(.success(Array(bytes[2..<(2 + length)]))) }
            // The rest of the TCP message arrives in later reads.
            readRest(connection, have: Array(bytes[2...]), need: length, finish: finish)
        }
    }

    private static func readRest(
        _ connection: NWConnection, have: [UInt8], need: Int, finish: @escaping @Sendable (Result<[UInt8], any Error>) -> Void
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_535) { data, _, _, error in
            if let error { return finish(.failure(error)) }
            guard let data, !data.isEmpty else { return finish(.failure(DNSError.failed)) }
            let all = have + [UInt8](data)
            if all.count >= need { finish(.success(Array(all[..<need]))) } else { readRest(connection, have: all, need: need, finish: finish) }
        }
    }
}
