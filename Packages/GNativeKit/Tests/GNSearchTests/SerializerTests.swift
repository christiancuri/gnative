import Foundation
@testable import GNSearch
import Testing

private func canon(_ input: String) -> String { QueryParser.parse(input).gmailString }

@Suite("GNSearch: Gmail string (ported from gn-search)")
struct SerializerTests {
    @Test(arguments: [
        "meeting", "meeting notes", "\"hello world\"", "from:ana@example.test", "to:bob cc:carol bcc:dave", "subject:hello",
        "label:work", "in:inbox", "is:unread", "has:attachment", "filename:pdf", "category:social", "after:2024/03/05",
        "before:2024/12/31", "after:1709600000", "older_than:1y", "newer_than:7d", "larger:10M", "smaller:500K", "larger:1000000",
        "list:news.example.test", "-spam", "-from:bob", "a OR b", "a OR b OR c", "from:a OR from:b", "label:\"My Label\"",
        "from:\"Ana Beltrão\"", "ação reunião", "+unicorn", "e-mail", "http://example.test",
    ])
    func simpleTermsRoundTripUnchanged(input: String) {
        #expect(canon(input) == input)
    }

    @Test func bracesBecomeOr() {
        #expect(canon("{from:a from:b}") == "from:a OR from:b")
        #expect(canon("x {a b c}") == "x (a OR b OR c)")
    }

    @Test func groupedOperatorsAreDistributed() {
        #expect(canon("subject:(dinner movie)") == "subject:dinner subject:movie")
        #expect(canon("from:(a OR b)") == "from:a OR from:b")
    }

    @Test func orInsideAndIsParenthesized() {
        #expect(canon("a b OR c d") == "a (b OR c) d")
        #expect(canon("x (a OR b)") == "x (a OR b)")
    }

    @Test func andInsideOrIsParenthesized() {
        #expect(canon("(a b) OR c") == "(a b) OR c")
        #expect(canon("{(a b) c}") == "(a b) OR c")
    }

    @Test func negatedGroups() {
        #expect(canon("-(a b)") == "-(a b)")
        #expect(canon("-(a OR b)") == "-(a OR b)")
        #expect(canon("-{a b}") == "-(a OR b)")
        #expect(canon("a OR -b") == "a OR -b")
    }

    @Test func operatorNamesAreLowercased() {
        #expect(canon("FROM:Ana IS:UNREAD") == "from:Ana is:unread")
    }

    @Test func curlyQuotesAreWrittenStraight() {
        #expect(canon("\u{201C}hello world\u{201D}") == "\"hello world\"")
    }

    @Test func dateFormatsAreNormalized() {
        #expect(canon("after:2024-3-5") == "after:2024/03/05")
        #expect(canon("after:03/05/2024") == "after:2024/03/05")
    }

    @Test func unitsAreNormalized() {
        #expect(canon("larger:10m") == "larger:10M")
        #expect(canon("older_than:2Y") == "older_than:2y")
    }

    @Test func invalidValuesAreSentAsTyped() {
        #expect(canon("after:yesterday") == "after:yesterday")
        #expect(canon("larger:big") == "larger:big")
    }

    @Test func wordsThatWouldBeMisreadAreQuoted() {
        #expect(QueryTerm.word("OR").gmailString == "\"OR\"")
        #expect(QueryTerm.word("-x").gmailString == "\"-x\"")
        #expect(QueryTerm.word("from:bob").gmailString == "\"from:bob\"")
        #expect(QueryTerm.word("two words").gmailString == "\"two words\"")
        #expect(QueryTerm.word("(x)").gmailString == "\"(x)\"")
    }

    @Test func quotesInsideTextAreDropped() {
        #expect(QueryTerm.phrase("say \"hi\" now").gmailString == "\"say hi now\"")
    }

    @Test func serializingTwiceIsStable() {
        for input in [
            "a b OR c d", "{a b} -c", "subject:(x y) from:{a b}", "-(a OR b) c", "((a))", "(a OR (b c)) d", "a OR (b OR c)",
            "-\"a b\" \"c\"", "from:a OR (to:b cc:c)", "--a", "-OR",
        ] {
            #expect(canon(canon(input)) == canon(input), "input: \(input)")
        }
    }

    @Test func parseSerializeParseKeepsTheTree() {
        for input in [
            "a b OR c d", "{a b} -c", "subject:(x y) from:{a b}", "-(a OR b) c", "(a OR (b c)) d", "from:a OR (to:b cc:c)",
            "label:\"My Label\" after:2024/01/01 -has:attachment", "\"exact phrase\" -\"other phrase\"",
            "larger:5M newer_than:3d is:unread in:inbox category:updates",
        ] {
            let first = QueryParser.parse(input)
            #expect(QueryParser.parse(first.gmailString) == first, "input: \(input)")
        }
    }

    @Test func canonicalFormOfGroupedQuery() {
        #expect(QueryParser.parse("{from:a from:b} subject:x").gmailString == "(from:a OR from:b) subject:x")
    }

    /// Property test (roundtrip.rs): the parser never fails and the Gmail string is a fixed point.
    @Test func randomInputsNeverFailAndStringIsAFixedPoint() {
        var generator = LCG(seed: 0xC0FF_EE00_1234_5678)
        for _ in 0..<5000 {
            let input = generator.input()
            let once = QueryParser.parse(input).gmailString
            let second = QueryParser.parse(once)
            #expect(second.gmailString == once, "input: \(input)")
            #expect(QueryParser.parse(second.gmailString) == second, "input: \(input)")
        }
    }

    @Test func diagnosticsDoNotChangeTheResult() {
        var generator = LCG(seed: 0xABCD_EF01_2345_6789)
        for _ in 0..<1000 {
            let input = generator.input()
            #expect(QueryParser.parseWithDiagnostics(input).query == QueryParser.parse(input), "input: \(input)")
        }
    }
}

/// Deterministic generator (Knuth LCG), as in the Rust property tests.
private struct LCG {
    var state: UInt64
    static let fragments = [
        "a", "b", "meeting", "ação", "日本", "e-mail", "+exact", "-", "--x", "-a", "-(", "(", ")", "{", "}", "\"", "\"x y\"",
        "\u{201C}q r\u{201D}", "OR", "AND", "or", ":", "from:", "from:ana", "to:\"b c\"", "cc:(x y)", "bcc:{p q}", "subject:",
        "subject:(a -b)", "label:\"My Label\"", "in:inbox", "in:", "is:unread", "is:weird", "has:attachment", "filename:pdf",
        "category:social", "before:2024/03/05", "after:03/05/2024", "after:1709600000", "after:soon", "older_than:7d",
        "newer_than:2y", "newer_than:x", "larger:10M", "smaller:5k", "larger:big", "list:a.b", "rfc822msgid:x@y", "http://x.y",
        "10:30", "from:me", "OR-b", "-OR", "x(y)", "{a b} c", "(a OR b) c", "-{a b}", "from:(a OR b)", "🙂",
    ]

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state >> 33
    }

    mutating func input() -> String {
        let count = 1 + Int(next() % 8)
        var out = ""
        for index in 0..<count {
            if index > 0, !next().isMultiple(of: 5) { out += " " }
            out += Self.fragments[Int(next() % UInt64(Self.fragments.count))]
        }
        return out
    }
}
