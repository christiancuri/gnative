import Foundation
@testable import GNAvatar
import os
import Testing

/// A scripted transport: each server answers with the given function per transport (UDP or TCP), without sockets.
private final class ScriptedTransport: DNSTransport {
    typealias Reply = @Sendable (_ query: [UInt8], _ tcp: Bool) -> [UInt8]?

    private let replies: [String: Reply]
    private let calls = OSAllocatedUnfairLock<[String]>(initialState: [])

    init(_ replies: [String: Reply]) { self.replies = replies }

    var log: [String] { calls.withLock { $0 } }

    func exchange(_ query: [UInt8], with server: DNSServer, tcp: Bool) async throws(DNSError) -> [UInt8] {
        calls.withLock { $0.append("\(server.host)/\(tcp ? "tcp" : "udp")") }
        guard let reply = replies[server.host]?(query, tcp) else {
            // A silent server: wait until the caller's timeout cancels this.
            try? await Task.sleep(for: .seconds(30))
            throw .failed
        }
        return reply
    }
}

/// Builds an answer to `query` (id and question repeated) with the given TXT records.
private func answer(_ query: [UInt8], txts: [String], truncated: Bool = false, rcode: UInt8 = 0) -> [UInt8] {
    var out = Array(query[..<2])
    out.append(contentsOf: [0x81 | (truncated ? 2 : 0), 0x80 | rcode, 0, 1, 0, UInt8(txts.count), 0, 0, 0, 0])
    out.append(contentsOf: query[12...])
    for text in txts {
        out.append(contentsOf: [0xC0, 0x0C, 0, 16, 0, 1, 0, 0, 0, 60])
        let rdata = [UInt8(text.utf8.count)] + Array(text.utf8)
        out.append(contentsOf: [UInt8(rdata.count >> 8), UInt8(rdata.count & 0xFF)])
        out.append(contentsOf: rdata)
    }
    return out
}

@Suite("GNAvatar SystemDNS")
struct SystemDNSTests {
    @Test func txtNXDomainAndFailure() async throws {
        let good = DNSServer(host: "10.0.0.1")
        let transport = ScriptedTransport([
            "10.0.0.1": { query, _ in answer(query, txts: ["v=BIMI1; l=https://e.com/a.svg"]) },
            "10.0.0.2": { query, _ in answer(query, txts: [], rcode: 3) },
            "10.0.0.3": { query, _ in answer(query, txts: [], rcode: 2) },
        ])
        let dns = SystemDNS(servers: [good], timeout: .seconds(2), transport: transport)
        #expect(try await dns.txt("default._bimi.example.com") == ["v=BIMI1; l=https://e.com/a.svg"])

        let nx = SystemDNS(servers: [DNSServer(host: "10.0.0.2")], timeout: .seconds(2), transport: transport)
        #expect(try await nx.txt("default._bimi.nope.com").isEmpty)

        // A server that fails and then one that answers: uses the second. No answer at all: error.
        let fallback = SystemDNS(servers: [DNSServer(host: "10.0.0.3"), good], timeout: .seconds(2), transport: transport)
        #expect(try await fallback.txt("a.example.com").count == 1)
        let silent = SystemDNS(servers: [DNSServer(host: "10.0.0.9")], timeout: .milliseconds(150), transport: transport)
        await #expect(throws: DNSError.failed) { try await silent.txt("a.example.com") }
        await #expect(throws: DNSError.failed) { try await SystemDNS(servers: [], transport: transport).txt("a.example.com") }
    }

    @Test func truncatedUDPFallsBackToTCP() async throws {
        let transport = ScriptedTransport([
            "10.0.0.1": { query, tcp in
                tcp ? answer(query, txts: ["v=BIMI1; l=https://big.example/l.svg"]) : answer(query, txts: [], truncated: true)
            },
        ])
        let dns = SystemDNS(servers: [DNSServer(host: "10.0.0.1")], transport: transport)
        #expect(try await dns.txt("default._bimi.big.example") == ["v=BIMI1; l=https://big.example/l.svg"])
        #expect(transport.log == ["10.0.0.1/udp", "10.0.0.1/tcp"])
    }
}
