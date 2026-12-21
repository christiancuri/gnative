import Foundation
@testable import GNAvatar
import Testing

@Suite("GNAvatar domain")
struct AvatarDomainTests {
    @Test func addresses() throws {
        let parsed = try #require(AvatarDomain.splitAddress(" Ana@Mail.GitHub.com "))
        #expect(parsed.local == "ana")
        #expect(parsed.domain == "mail.github.com")
        for bad in ["nobody", "@x.com", "a@localhost", "a@1.2.3.4", "a@ex ample.com", "a@xn--é.com"] {
            #expect(AvatarDomain.splitAddress(bad) == nil, Comment(rawValue: bad))
        }
    }

    @Test func orgDomains() {
        #expect(AvatarDomain.orgDomain("mail.github.com") == "github.com")
        #expect(AvatarDomain.orgDomain("github.com") == "github.com")
        #expect(AvatarDomain.orgDomain("a.b.example.co.uk") == "example.co.uk")
        #expect(AvatarDomain.orgDomain("shop.empresa.com.br") == "empresa.com.br")
        #expect(AvatarDomain.orgDomain("co.uk") == nil)
        #expect(AvatarDomain.orgDomain("someone.github.io") == "someone.github.io")
        #expect(AvatarDomain.within("www.github.com", org: "github.com"))
        #expect(AvatarDomain.within("github.com", org: "github.com"))
        #expect(!AvatarDomain.within("evilgithub.com", org: "github.com"))
        #expect(!AvatarDomain.within("github.com.evil.io", org: "github.com"))
    }

    @Test func genericDomains() {
        for domain in ["gmail.com", "outlook.com", "yahoo.co.uk", "hotmail.fr", "live.com.br", "icloud.com", "uol.com.br"] {
            #expect(AvatarDomain.isGeneric(org: domain), Comment(rawValue: domain))
        }
        for domain in ["github.com", "empresa.com.br", "outlook-corp.com", "livestorm.co"] {
            #expect(!AvatarDomain.isGeneric(org: domain), Comment(rawValue: domain))
        }
        #expect(AvatarDomain.isGenericDomain("Gmail.com") && !AvatarDomain.isGenericDomain("github.com"))
    }

    @Test func automatedSenders() {
        for address in ["no-reply@example.com", "NoReply@example.com", "do_not_reply@example.com", "donotreply+abc@example.com",
                        "mailer-daemon@example.com", "postmaster@example.com", "bounces+123-abc@mail.example.com",
                        "notifications@example.com", "no.reply@example.com"] {
            #expect(AutomatedSender.isAutomated(address), Comment(rawValue: address))
        }
        for address in ["ana@example.com", "reply@example.com", "john.reply@example.com", "support@example.com", "not an address"] {
            #expect(!AutomatedSender.isAutomated(address), Comment(rawValue: address))
        }
    }
}

@Suite("GNAvatar BIMI and favicon")
struct BIMIAndFaviconTests {
    @Test func records() {
        func parse(_ txt: String) -> String? { BIMI.parseRecord(txt)?.absoluteString }
        #expect(parse("v=BIMI1; l=https://cdn.example.com/logo.svg; a=https://x/y.pem") == "https://cdn.example.com/logo.svg")
        #expect(parse("V=bimi1;L=https://e.com/a.svg") == "https://e.com/a.svg")
        #expect(parse("v=BIMI1; l=") == nil)
        #expect(parse("v=BIMI1; l=http://e.com/a.svg") == nil)
        #expect(parse("v=BIMI1; l=file:///etc/passwd") == nil)
        #expect(parse("v=spf1 -all") == nil)
        #expect(parse("l=https://e.com/a.svg") == nil)
        #expect(BIMI.findLogoURL(["v=spf1 -all", "v=BIMI1;l=https://e.com/a.svg"]) != nil)
    }

    @Test func svgValidation() {
        let good = "<?xml version=\"1.0\"?><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><title>x</title>"
            + "<circle cx=\"5\" cy=\"5\" r=\"4\" fill=\"#fff\"/><path id=\"p\" d=\"M0 0\"/></svg>"
        #expect(BIMI.validateSVG(Data(good.utf8)))
        #expect(BIMI.validateSVG(Data("<svg viewBox=\"0 0 1 1\"><use href=\"#p\"/></svg>".utf8)))
        let bad = [
            "<svg><script>alert(1)</script></svg>", "<svg onload=\"x()\"></svg>", "<svg><foreignObject/></svg>",
            "<svg><image href=\"data:image/png;base64,AA\"/></svg>", "<svg><use xlink:href=\"https://evil/x.svg#a\"/></svg>",
            "<svg><a href=\"#x\"><rect/></a></svg>", "<svg><set attributeName=\"x\"/></svg>",
            "<!DOCTYPE svg [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><svg/>", "<svg style=\"fill:url(http://x/y)\"/>",
            "<html><body><svg/></body></html>", "PNG not svg", "",
        ]
        for svg in bad {
            #expect(!BIMI.validateSVG(Data(svg.utf8)), Comment(rawValue: svg))
        }
        var big = Data("<svg>".utf8)
        big.append(Data(repeating: 0x20, count: BIMI.maxSVGBytes))
        #expect(!BIMI.validateSVG(big))
    }

    @Test func findsIconsWithTouchFirst() {
        let html = """
        <!doctype html><head><LINK REL="shortcut icon" HREF='/f.ico'>
        <link rel=stylesheet href=/a.css><link href="/touch.png" rel="apple-touch-icon" sizes="180x180"/>
        <link rel="mask-icon" href="/m.svg"><link rel="icon" type="image/png" href=https://cdn.x.com/i.png>
        <linkfoo rel="icon" href="/no"><link rel="icon"></head>
        """
        #expect(Favicon.iconLinks(html) == ["/touch.png", "/f.ico", "https://cdn.x.com/i.png"])
        #expect(Favicon.iconLinks("<p>no links</p>").isEmpty)
        #expect(Favicon.iconLinks("<link rel=icon href=/x").isEmpty)
    }
}

@Suite("GNAvatar cache")
struct AvatarCacheTests {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("gn-avatar-\(UUID().uuidString)")
    }

    @Test func hitsMissesAndTTL() throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = AvatarCache(directory: dir)
        #expect(cache.get("favicon", "github.com") == nil)
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        try cache.putHit("favicon", "github.com", .init(url: "https://github.com/a.png", ext: "png", bytes: png), now: 1000)
        let record = try #require(cache.get("favicon", "github.com"))
        #expect(record.isFresh(now: 1000 + AvatarCache.hitTTL - 1))
        #expect(!record.isFresh(now: 1000 + AvatarCache.hitTTL))
        #expect(try Data(contentsOf: #require(cache.lookupImage("favicon", "github.com"))) == png)
        // A miss does not erase an existing image.
        try cache.putMiss("favicon", "github.com", url: nil, now: 5000)
        #expect(cache.lookupImage("favicon", "github.com") != nil)
        // A new miss lasts one day.
        try cache.putMiss("favicon", "x.org", url: nil, now: 0)
        let miss = try #require(cache.get("favicon", "x.org"))
        #expect(miss.isFresh(now: AvatarCache.missTTL - 1) && !miss.isFresh(now: AvatarCache.missTTL))
        #expect(cache.lookupImage("favicon", "x.org") == nil)
        // A new extension removes the old file.
        try cache.putHit("favicon", "github.com", .init(url: "u", ext: "ico", bytes: Data([0, 0, 1, 0, 1, 0, 1])), now: 9)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("favicon").path)
        #expect(!files.contains { $0.hasSuffix(".png") }, Comment(rawValue: "\(files)"))
    }

    @Test func stemsAreSafe() {
        let stem = AvatarCache.stem("../../etc/passwd@evil.com")
        #expect(!stem.contains("/") && stem.count < 70, Comment(rawValue: stem))
        #expect(AvatarCache.stem("a@b.com") != AvatarCache.stem("a@b.co"))
    }
}

@Suite("GNAvatar DNS wire format and address checks")
struct DNSWireTests {
    /// An answer with TXT records of several strings, using a compression pointer for the name.
    static func response(id: UInt16, name: String, txts: [[String]], flags: UInt8 = 0, rcode: UInt8 = 0) throws -> [UInt8] {
        var out: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 0x81 | flags, 0x80 | rcode, 0, 1, 0, UInt8(txts.count), 0, 0, 0, 0]
        let query = try #require(DNSWire.buildQuery(id: id, name: name))
        out.append(contentsOf: query[12...])
        for strings in txts {
            out.append(contentsOf: [0xC0, 0x0C, 0, 16, 0, 1, 0, 0, 0, 60])
            let rdata = strings.flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) }
            out.append(contentsOf: [UInt8(rdata.count >> 8), UInt8(rdata.count & 0xFF)])
            out.append(contentsOf: rdata)
        }
        return out
    }

    @Test func queryAndResponseRoundtrip() throws {
        let query = try #require(DNSWire.buildQuery(id: 7, name: "default._bimi.example.com"))
        #expect(Array(query[..<2]) == [0, 7])
        #expect(query.last == 1)
        let answer = try Self.response(id: 7, name: "default._bimi.example.com", txts: [["v=BIMI1; l=https://e", "x.com/l.svg"]])
        let parsed = try #require(DNSWire.parseResponse(answer, id: 7))
        #expect(parsed.txts == ["v=BIMI1; l=https://ex.com/l.svg"])
        #expect(!parsed.truncated)
        // Another id, NXDOMAIN, SERVFAIL and garbage.
        #expect(DNSWire.parseResponse(answer, id: 8) == nil)
        #expect(try DNSWire.parseResponse(Self.response(id: 7, name: "a.b", txts: [], rcode: 3), id: 7)?.txts.isEmpty == true)
        #expect(try DNSWire.parseResponse(Self.response(id: 7, name: "a.b", txts: [], rcode: 2), id: 7) == nil)
        #expect(DNSWire.parseResponse(Array(answer[..<20]), id: 7) == nil)
        #expect(DNSWire.buildQuery(id: 1, name: "a..b") == nil)
    }

    @Test func resolvConf() {
        let servers = DNSWire.parseResolvConf("# c\nsearch lan\nnameserver 192.168.1.1\nnameserver fe80::1%en0\nnameserver 2001:db8::1\n")
        #expect(servers == [DNSServer(host: "192.168.1.1"), DNSServer(host: "2001:db8::1")])
    }

    @Test func publicAddresses() {
        for ip in ["8.8.8.8", "1.1.1.1", "2606:4700::1111", "::ffff:8.8.8.8"] {
            #expect(IPAddressCheck.isPublic(literal: ip) == true, Comment(rawValue: ip))
        }
        let nonPublic = [
            "127.0.0.1", "10.0.0.5", "192.168.1.1", "172.16.0.1", "169.254.1.1", "100.64.0.1", "0.0.0.0", "224.0.0.1", "255.255.255.255",
            "::1", "fe80::1", "fd00::1", "::ffff:10.0.0.1", "2001:db8::1",
        ]
        for ip in nonPublic {
            #expect(IPAddressCheck.isPublic(literal: ip) == false, Comment(rawValue: ip))
        }
        #expect(IPAddressCheck.isPublic(literal: "example.com") == nil)
    }

    @Test func sniffing() {
        #expect(ImageSniffer.extensionFor(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x78])) == "png")
        #expect(ImageSniffer.extensionFor(Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])) == "jpg")
        #expect(ImageSniffer.extensionFor(Data("GIF89a..".utf8)) == "gif")
        #expect(ImageSniffer.extensionFor(Data("RIFF\0\0\0\0WEBPVP8 ".utf8)) == "webp")
        #expect(ImageSniffer.extensionFor(Data([0, 0, 1, 0, 1, 0, 16, 16])) == "ico")
        #expect(ImageSniffer.extensionFor(Data("<html>".utf8)) == nil)
        #expect(ImageSniffer.extensionFor(Data("<svg xmlns=\"\">".utf8)) == nil)
        #expect(ImageSniffer.extensionFor(Data()) == nil)
    }
}
