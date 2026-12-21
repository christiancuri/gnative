import Foundation
@testable import GNSearch
import Testing

private func word(_ text: String) -> QueryExpr { .term(.word(text)) }
private func phrase(_ text: String) -> QueryExpr { .term(.phrase(text)) }
private func from(_ value: String) -> QueryExpr { .term(.address(.from, value)) }
private func subject(_ value: String) -> QueryExpr { .term(.subject(value)) }
private func expr(_ input: String) -> QueryExpr { QueryParser.parse(input).expression }
private func raw(_ name: String, _ value: String) -> QueryExpr { .term(.other(name: name, value: value)) }

@Suite("GNSearch: parser (ported from gn-search)")
struct ParserTests {
    @Test func emptyAndBlankInputIsTheEmptyQuery() {
        #expect(QueryParser.parse("").isEmpty)
        #expect(QueryParser.parse("   \t ").isEmpty)
    }

    @Test func bareWordsAreAnded() {
        #expect(expr("meeting notes") == .and([word("meeting"), word("notes")]))
    }

    @Test func quotedPhrase() {
        #expect(expr("\"hello world\"") == phrase("hello world"))
        #expect(expr("a \"b c\" d") == .and([word("a"), phrase("b c"), word("d")]))
    }

    @Test func curlyQuotesWorkLikeStraightQuotes() {
        #expect(expr("\u{201C}hello world\u{201D}") == phrase("hello world"))
        #expect(expr("subject:\u{201C}a b\u{201D}") == subject("a b"))
    }

    @Test func addressOperators() {
        #expect(expr("from:ana@example.test") == from("ana@example.test"))
        #expect(expr("to:a cc:b bcc:c") == .and([.term(.address(.to, "a")), .term(.address(.cc, "b")), .term(.address(.bcc, "c"))]))
    }

    @Test func operatorNamesIgnoreCaseButValuesKeepIt() {
        #expect(expr("FROM:Ana") == from("Ana"))
        #expect(expr("Is:UNREAD") == .term(.flag(.unread)))
    }

    @Test func subjectLabelInIsHasFilenameCategory() {
        #expect(expr("subject:hello") == subject("hello"))
        #expect(expr("label:work") == .term(.label("work")))
        #expect(expr("in:inbox") == .term(.folder(.inbox)))
        #expect(expr("is:starred") == .term(.flag(.starred)))
        #expect(expr("has:attachment") == .term(.has(.attachment)))
        #expect(expr("filename:pdf") == .term(.filename("pdf")))
        #expect(expr("category:promotions") == .term(.category(.promotions)))
    }

    @Test func unknownValuesOfTypedOperatorsAreKept() {
        #expect(expr("in:my-label") == .term(.folder(.other("my-label"))))
        #expect(expr("is:weird") == .term(.flag(.other("weird"))))
        #expect(Category(parsing: "Meu-Rotulo").text == "Meu-Rotulo")
        #expect(HasKind.attachment.isKnown && !HasKind.other("x").isKnown)
    }

    @Test func quotedOperatorValues() {
        #expect(expr("label:\"My Label\"") == .term(.label("My Label")))
        #expect(expr("from:\"Ana Beltrão\"") == from("Ana Beltrão"))
        #expect(expr("filename:\"report final.pdf\"") == .term(.filename("report final.pdf")))
    }

    @Test func dateOperators() {
        #expect(expr("after:2024/03/05") == .term(.date(.after, .ymd(year: 2024, month: 3, day: 5))))
        #expect(expr("before:2024-12-31") == .term(.date(.before, .ymd(year: 2024, month: 12, day: 31))))
        #expect(expr("after:03/05/2024") == .term(.date(.after, .ymd(year: 2024, month: 3, day: 5))))
        #expect(expr("before:1709600000") == .term(.date(.before, .epoch(1_709_600_000))))
    }

    @Test func invalidDatesArePreservedAsRawOperators() {
        let (query, diagnostics) = QueryParser.parseWithDiagnostics("after:yesterday before:2024/13/40")
        #expect(query.expression == .and([raw("after", "yesterday"), raw("before", "2024/13/40")]))
        #expect(diagnostics.count == 2)
        #expect(diagnostics[0].kind == .invalidOperatorValue(name: "after", value: "yesterday"))
    }

    @Test func relativeDates() {
        #expect(expr("newer_than:7d") == .term(.relative(.newerThan, amount: 7, unit: .day)))
        #expect(expr("older_than:1Y") == .term(.relative(.olderThan, amount: 1, unit: .year)))
        #expect(expr("older_than:2m") == .term(.relative(.olderThan, amount: 2, unit: .month)))
    }

    @Test func sizes() {
        #expect(expr("larger:10M") == .term(.size(.larger, Size(amount: 10, unit: .megabytes))))
        #expect(expr("smaller:500k") == .term(.size(.smaller, Size(amount: 500, unit: .kilobytes))))
        #expect(expr("larger:1000000") == .term(.size(.larger, Size(amount: 1_000_000, unit: .bytes))))
    }

    @Test func sizeBytesUse1024UnitsAndSaturate() {
        #expect(Size(amount: 10, unit: .megabytes).bytes == 10 * 1024 * 1024)
        #expect(Size(amount: .max, unit: .gigabytes).bytes == .max)
    }

    @Test func badRelativeAndSizeValuesArePreserved() {
        #expect(expr("newer_than:soon") == raw("newer_than", "soon"))
        #expect(expr("larger:big") == raw("larger", "big"))
    }

    @Test func knownButUnmodeledOperatorsArePreserved() {
        #expect(expr("list:news.example.test") == raw("list", "news.example.test"))
        #expect(expr("rfc822msgid:abc@example.test") == raw("rfc822msgid", "abc@example.test"))
    }

    @Test func unknownOperatorsArePlainWords() {
        #expect(expr("http://example.test") == word("http://example.test"))
        #expect(expr("foo:bar") == word("foo:bar"))
        #expect(expr("10:30") == word("10:30"))
    }

    @Test func negationPrefix() {
        #expect(expr("-spam") == .negation(word("spam")))
        #expect(expr("-from:bob") == .negation(from("bob")))
        #expect(expr("-\"a b\"") == .negation(phrase("a b")))
        #expect(expr("a -b") == .and([word("a"), .negation(word("b"))]))
    }

    @Test func hyphenInsideAWordIsNotANegation() {
        #expect(expr("e-mail") == word("e-mail"))
        #expect(expr("well-known") == word("well-known"))
    }

    @Test func loneHyphenIsIgnored() {
        #expect(expr("a - b") == .and([word("a"), word("b")]))
        #expect(expr("a -") == word("a"))
    }

    @Test func orKeywordBindsTighterThanImplicitAnd() {
        #expect(expr("a b OR c d") == .and([word("a"), .or([word("b"), word("c")]), word("d")]))
        #expect(expr("from:a OR from:b subject:x") == .and([.or([from("a"), from("b")]), subject("x")]))
    }

    @Test func chainedOr() {
        #expect(expr("a OR b OR c") == .or([word("a"), word("b"), word("c")]))
    }

    @Test func lowercaseOrAndAndAreWords() {
        #expect(expr("a or b") == .and([word("a"), word("or"), word("b")]))
    }

    @Test func explicitAndIsTheSameAsJuxtaposition() {
        #expect(expr("a AND b") == .and([word("a"), word("b")]))
        #expect(expr("a OR b AND c") == .and([.or([word("a"), word("b")]), word("c")]))
    }

    @Test func negationInsideOr() {
        #expect(expr("a OR -b") == .or([word("a"), .negation(word("b"))]))
    }

    @Test func parenthesesGroup() {
        #expect(expr("(a b) OR c") == .or([.and([word("a"), word("b")]), word("c")]))
        #expect(expr("x (a OR b)") == .and([word("x"), .or([word("a"), word("b")])]))
        #expect(expr("-(a b)") == .negation(.and([word("a"), word("b")])))
    }

    @Test func bracesAreAnOrGroup() {
        #expect(expr("{from:a from:b}") == .or([from("a"), from("b")]))
        #expect(expr("x {a b c}") == .and([word("x"), .or([word("a"), word("b"), word("c")])]))
        #expect(expr("{(a b) c}") == .or([.and([word("a"), word("b")]), word("c")]))
    }

    @Test func operatorsDistributeOverGroups() {
        #expect(expr("subject:(dinner movie)") == .and([subject("dinner"), subject("movie")]))
        #expect(expr("from:(a OR b)") == .or([from("a"), from("b")]))
        #expect(expr("from:{a b}") == .or([from("a"), from("b")]))
        #expect(expr("subject:(-a b)") == .and([.negation(subject("a")), subject("b")]))
        #expect(expr("subject:(\"a b\" c)") == .and([subject("a b"), subject("c")]))
    }

    @Test func nestedOperatorInsideADistributedGroupIsUntouched() {
        #expect(expr("subject:(a from:b)") == .and([subject("a"), from("b")]))
    }

    @Test func wordsMayTouchParentheses() {
        #expect(expr("(a)OR(b)") == .or([word("a"), word("b")]))
    }

    @Test func recoversFromUnbalancedInput() {
        var result = QueryParser.parseWithDiagnostics("a) b")
        #expect(result.query.expression == .and([word("a"), word("b")]))
        #expect(result.diagnostics[0].kind == .strayClose(")"))
        result = QueryParser.parseWithDiagnostics("(a b")
        #expect(result.query.expression == .and([word("a"), word("b")]))
        #expect(result.diagnostics[0].kind == .unclosedGroup(")"))
        result = QueryParser.parseWithDiagnostics("{a b")
        #expect(result.query.expression == .or([word("a"), word("b")]))
        #expect(result.diagnostics[0].kind == .unclosedGroup("}"))
    }

    @Test func unterminatedQuoteRunsToTheEnd() {
        let (query, diagnostics) = QueryParser.parseWithDiagnostics("a \"b c")
        #expect(query.expression == .and([word("a"), phrase("b c")]))
        #expect(diagnostics[0].kind == .unterminatedQuote && diagnostics[0].offset == 2)
    }

    @Test func emptyOperatorValueIsDropped() {
        let (query, diagnostics) = QueryParser.parseWithDiagnostics("from: hello")
        #expect(query.expression == word("hello"))
        #expect(diagnostics[0].kind == .emptyOperatorValue("from"))
        #expect(QueryParser.parse("from:").isEmpty)
    }

    @Test func danglingOrIsDropped() {
        let (query, diagnostics) = QueryParser.parseWithDiagnostics("OR a OR")
        #expect(query.expression == word("a"))
        #expect(diagnostics.count == 2 && diagnostics.allSatisfy { $0.kind == .danglingOr })
    }

    @Test func emptyGroupsAndPhrasesVanish() {
        for input in ["()", "{}", "\"\"", "\"   \""] { #expect(QueryParser.parse(input).isEmpty) }
        #expect(expr("a () b") == .and([word("a"), word("b")]))
    }

    @Test func plusPrefixStaysInTheWord() {
        #expect(expr("+unicorn") == word("+unicorn"))
    }

    @Test func unicodeWordsAndValues() {
        #expect(expr("ação") == word("ação"))
        #expect(expr("subject:reunião") == subject("reunião"))
        #expect(expr("日本語 検索") == .and([word("日本語"), word("検索")]))
    }

    @Test func meIsKeptAsAValue() {
        #expect(expr("from:me") == from("me"))
    }

    @Test func neverLoopsOrCrashesOnHostileInput() {
        let inputs = [
            "((((((", "))))))", "{{{{", "}}}}", "\"", "\"\"\"", "-", "--", "---a", "-(-(-(", ":", "::", "from:from:", "from:(((",
            "OR OR OR", "AND", "-OR", "a:(b:(c:(d)))", "\u{201C}", "(\"", "{\"", "subject:\"", "-\"", "🙂", "from:🙂", "(-)", "{-}",
            "(a OR)", "{a OR}",
        ]
        for input in inputs { _ = QueryParser.parseWithDiagnostics(input) }
    }

    // MARK: AST constructors (ast.rs)

    @Test func andFlattensAndDropsEmpties() {
        let nested = QueryExpr.conjunction([word("a"), .conjunction([word("b"), word("c")]), .empty, .disjunction([word("d"), word("e")])])
        #expect(nested == .and([word("a"), word("b"), word("c"), .or([word("d"), word("e")])]))
    }

    @Test func singleItemGroupsCollapse() {
        #expect(QueryExpr.conjunction([word("a")]) == word("a"))
        #expect(QueryExpr.disjunction([word("a"), .empty]) == word("a"))
        #expect(QueryExpr.conjunction([]).isEmpty && QueryExpr.disjunction([]).isEmpty)
    }

    @Test func orFlattensNestedOr() {
        #expect(QueryExpr.disjunction([word("a"), .disjunction([word("b"), word("c")])]) == .or([word("a"), word("b"), word("c")]))
    }

    @Test func notEliminatesDoubleNegationAndEmpty() {
        #expect(QueryExpr.negation(.negation(word("a"))) == word("a"))
        #expect(QueryExpr.negation(.empty).isEmpty)
        #expect(QueryExpr.negation(word("a")) == .not(word("a")))
    }
}
