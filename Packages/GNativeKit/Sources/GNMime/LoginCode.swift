import Foundation

/// What was found.
public enum LoginCodeKind: Equatable, Sendable, Codable {
    /// A code to type (no spaces or hyphens: `123 456` becomes `123456`).
    case code(String)
    /// A link that signs in directly (magic link).
    case link(URL)
}

/// How much the detector trusts the finding.
public enum LoginConfidence: Int, Comparable, Sendable, Codable {
    /// Only the subject talks about login and the code is alone on its line.
    case low
    /// A keyword is in the same stretch, but far.
    case medium
    /// The keyword sits next to the code (same line or neighbouring line).
    case high

    public static func < (lhs: LoginConfidence, rhs: LoginConfidence) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A login code or magic link found in a message.
public struct LoginCode: Equatable, Sendable, Codable {
    public var kind: LoginCodeKind
    public var confidence: LoginConfidence

    public init(kind: LoginCodeKind, confidence: LoginConfidence) {
        self.kind = kind
        self.confidence = confidence
    }

    public var code: String? {
        if case let .code(value) = kind { return value }
        return nil
    }

    public var link: URL? {
        if case let .link(url) = kind { return url }
        return nil
    }
}

/// Detector of login codes (4 to 8 characters next to a login keyword in English, Portuguese, Spanish, German or French) and of
/// magic links. Dates, amounts, phones, postal codes, years, card endings and order numbers do not count. A pure function: nothing leaves
/// the machine.
public enum LoginCodeDetector {
    private static let wordKeywords: Set<String> = [
        "otp", "passcode", "pin", "login", "signin", "logon", "token",
        "2fa", "mfa", "senha", "password", "passwort", "kennwort", "connexion", "verificacao",
        "verificacion", "verification", "confirmacao", "confirmacion",
    ]
    private static let stemKeywords: [String] = [
        "verif", "authent", "autentic", "anmeld", "einmal", "bestatigung", "sicherheitscode", "one-time",
        "onetime", "one time", "sign in", "sign-in", "log in", "log-in", "two-factor", "two factor",
        "security code", "iniciar sesion", "inicio de sesion", "iniciar sessao", "usage unique", "uso unico",
        "mot de passe", "magic link", "magic-link",
        // The bare word "code" is not a keyword ("code check", "source code", "promo code"): only OTP phrases are.
        "access code", "auth code", "confirmation code", "confirm code", "secure code", "your code is", "your code:",
        "enter this code", "enter the code", "enter your code", "codigo de acesso", "codigo de acceso",
        "codigo de seguranca", "codigo de seguridad", "codigo de entrada", "login code", "otp code",
    ]
    /// Phrases that make a subject clearly a code mail even when the sender is a notification bot.
    private static let subjectCodePhrases: [String] = [
        "verification code", "security code", "sign-in code", "sign in code", "login code", "log in code", "one-time",
        "one time", "otp", "confirmation code", "two-factor", "2fa", "your code is", "access code", "auth code",
        "codigo de verificacao", "codigo de acesso", "codigo de seguranca", "codigo de verificacion",
        "verifizierungscode", "anmeldecode", "code de verification",
    ]
    private static let botDomains: [String] = [
        "github.com", "gitlab", "circleci", "travis-ci", "bitbucket", "buildkite", "jenkins", "dev.azure.com",
        "azure-devops", "visualstudio.com", "appveyor", "drone.io", "codecov", "readthedocs",
    ]
    private static let botLocalParts: Set<String> = [
        "notifications", "notification", "ci", "builds", "build", "actions", "pipeline", "pipelines", "jenkins",
        "noreply-ci", "gitlab", "alerts",
    ]
    /// Words right before a token that say it is an identifier (commit, run, PR), not a code.
    private static let identifierBefore: Set<String> = [
        "commit", "commits", "sha", "hash", "run", "runs", "pr", "pull", "attempt", "build", "merge", "revision", "rev",
        "branch", "tag", "release",
    ]
    private static let labelWords: Set<String> = [
        "code", "codes", "codigo", "kode", "otp", "pin", "passcode", "password", "token", "senha", "passwort",
    ]
    private static let copulas: Set<String> = ["is", "es", "ist", "e", "est", "lautet", "eh"]
    private static let notACodeBefore: Set<String> = [
        "order", "orders", "pedido", "pedidos", "invoice", "fatura", "nota", "tracking", "rastreio",
        "ticket", "case", "protocolo", "protocol", "reference", "referencia", "ref", "booking", "reserva",
        "bestellung", "bestellnummer", "commande", "facture", "numero", "account", "conta", "cuenta",
        "konto", "zip", "zipcode", "postal", "cep", "phone", "telefone", "tel", "celular", "fone",
        "whatsapp", "cpf", "cnpj", "ssn", "iban", "card", "cartao", "tarjeta", "karte", "carte", "ending",
        "final", "terminado", "terminando", "last", "promo", "coupon", "cupom", "cupon", "discount",
        "desconto", "voucher", "gift", "referral", "item", "sku", "product", "produto",
    ]
    private static let notACodeAfter: Set<String> = [
        "usd", "brl", "eur", "gbp", "reais", "real", "dollars", "dolares", "euros", "pts", "points",
        "pontos", "km", "kg", "mg", "ml", "min", "minutes", "minutos", "minuten", "hours", "horas", "days",
        "dias", "seconds", "segundos", "am", "pm", "h", "hrs", "items", "itens", "users", "usuarios",
        "views",
    ]
    private static let currencyBefore: Set<String> = [
        "usd", "brl", "eur", "gbp", "r$", "us$", "$",
    ]
    private static let months: Set<String> = [
        "jan", "january", "janeiro", "enero", "januar", "janvier", "feb", "february", "fevereiro", "febrero",
        "februar", "fevrier", "mar", "march", "marco", "marzo", "marz", "mars", "apr", "april", "abril",
        "avril", "may", "maio", "mayo", "mai", "jun", "june", "junho", "junio", "juni", "juin", "jul",
        "july", "julho", "julio", "juli", "juillet", "aug", "august", "agosto", "aout", "sep", "sept",
        "september", "setembro", "septiembre", "septembre", "oct", "october", "outubro", "octubre",
        "oktober", "octobre", "nov", "november", "novembro", "noviembre", "novembre", "dec", "december",
        "dezembro", "diciembre", "dezember", "decembre",
    ]
    private static let linkHints: [String] = [
        "magic", "signin", "sign-in", "sign_in", "login", "log-in", "log_in", "verify", "auth", "token",
    ]
    private static let strongLinkHints: [String] = [
        "magic", "signin", "sign-in", "sign_in", "login", "log-in", "log_in",
    ]
    private static let linkExcluded: [String] = [
        "unsubscribe", "optout", "opt-out", "opt_out", "preferences", "privacy", "terms", "pixel", "forgot",
        "reset-password", "resetpassword",
    ]

    private static let nearBefore = 80
    private static let nearAfter = 50
    private static let nearWide = 200

    /// Looks for a code or magic link. `htmlLinks` are the `href`s of the HTML in document order (the main button usually comes
    /// first). A code beats a link unless the link is more trusted.
    public static func detect(subject: String, text: String, htmlLinks: [URL] = [], sender: String? = nil) -> LoginCode? {
        if let sender, isNotificationBot(sender), !subjectIsCodeMail(subject) { return nil }
        let haystack = Haystack(subject: subject, text: text)
        let code = candidates(haystack).sorted {
            $0.confidence != $1.confidence ? $0.confidence > $1.confidence : $0.start < $1.start
        }.first

        var link: (url: URL, level: LoginConfidence)?
        for url in htmlLinks + textURLs(text) {
            if let level = linkConfidence(url, haystack), link.map({ level > $0.level }) ?? true {
                link = (url, level)
            }
        }
        switch (code, link) {
        case let (code?, link?):
            return link.level > code.confidence
                ? LoginCode(kind: .link(link.url), confidence: link.level)
                : LoginCode(kind: .code(code.value), confidence: code.confidence)
        case let (code?, nil): return LoginCode(kind: .code(code.value), confidence: code.confidence)
        case let (nil, link?): return LoginCode(kind: .link(link.url), confidence: link.level)
        case (nil, nil): return nil
        }
    }

    // MARK: - Text

    private typealias Scalars = [Unicode.Scalar]

    private static func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    private static func isASCIIAlnum(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (scalar.properties.isAlphabetic || (scalar.value >= 0x30 && scalar.value <= 0x39))
    }

    private static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 0x30 && scalar.value <= 0x39 }
    private static func isASCIIAlpha(_ scalar: Unicode.Scalar) -> Bool { scalar.isASCII && scalar.properties.isAlphabetic }

    /// Lower case without accent, one scalar for one (so the indexes match the original text).
    private static func fold(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        let lowered = scalar.properties.lowercaseMapping.unicodeScalars.first ?? scalar
        switch lowered {
        case "á", "à", "â", "ã", "ä", "å": return "a"
        case "é", "è", "ê", "ë": return "e"
        case "í", "ì", "î", "ï": return "i"
        case "ó", "ò", "ô", "õ", "ö": return "o"
        case "ú", "ù", "û", "ü": return "u"
        case "ç": return "c"
        case "ñ": return "n"
        default: return lowered
        }
    }

    private static func string(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars))
    }

    private struct Haystack {
        var chars: Scalars
        var folded: Scalars
        var subjectLength: Int
        var keywords: [(start: Int, end: Int)] = []

        init(subject: String, text: String) {
            var all = Array(subject.unicodeScalars)
            subjectLength = all.count
            all.append("\n")
            all += text.unicodeScalars
            chars = all
            folded = all.map(LoginCodeDetector.fold)
            keywords = findKeywords()
        }

        private func startsWith(_ index: Int, _ needle: String) -> Bool {
            var cursor = index
            for scalar in needle.unicodeScalars {
                guard cursor < folded.count, folded[cursor] == scalar else { return false }
                cursor += 1
            }
            return true
        }

        private func isWord(_ index: Int) -> Bool { LoginCodeDetector.isAlphanumeric(folded[index]) }

        private func findKeywords() -> [(start: Int, end: Int)] {
            var found: [(Int, Int)] = []
            var index = 0
            while index < folded.count {
                guard isWord(index), index == 0 || !isWord(index - 1) else { index += 1; continue }
                var hit: Int?
                for stem in LoginCodeDetector.stemKeywords where startsWith(index, stem) {
                    hit = max(hit ?? 0, stem.unicodeScalars.count)
                }
                if hit == nil {
                    for word in LoginCodeDetector.wordKeywords where startsWith(index, word) {
                        let length = word.unicodeScalars.count
                        let afterIndex = index + length
                        let ends = afterIndex >= folded.count || !isWord(afterIndex)
                        let plural = afterIndex < folded.count && folded[afterIndex] == "s"
                            && (afterIndex + 1 >= folded.count || !isWord(afterIndex + 1))
                        if ends || plural { hit = max(hit ?? 0, length) }
                    }
                }
                if let length = hit {
                    found.append((index, index + length))
                    index += length
                } else {
                    index += 1
                }
            }
            return found
        }

        func newlines(_ from: Int, _ to: Int) -> Int {
            let low = min(from, to)
            let high = max(from, to)
            return chars[low..<high].filter { $0 == "\n" }.count
        }

        var hasSubjectKeyword: Bool { keywords.contains { $0.start < subjectLength } }
        var hasAnyKeyword: Bool { !keywords.isEmpty }
    }

    private struct Run {
        var start: Int
        var end: Int
    }

    private static func runs(_ chars: Scalars) -> [Run] {
        var out: [Run] = []
        var index = 0
        while index < chars.count {
            if isASCIIAlnum(chars[index]) {
                let start = index
                while index < chars.count, isASCIIAlnum(chars[index]) { index += 1 }
                out.append(Run(start: start, end: index))
            } else {
                index += 1
            }
        }
        return out
    }

    private static func isSeparator(_ scalar: Unicode.Scalar) -> Bool { "-./:,".unicodeScalars.contains(scalar) }

    /// The words right before `position`, nearest first, up to `count`.
    private static func wordsBefore(_ folded: Scalars, _ position: Int, _ count: Int) -> [String] {
        var words: [String] = []
        var index = position
        while words.count < count, index > 0 {
            while index > 0, !isAlphanumeric(folded[index - 1]), folded[index - 1] != "$" { index -= 1 }
            let end = index
            while index > 0, isAlphanumeric(folded[index - 1]) || folded[index - 1] == "$" { index -= 1 }
            if index == end { break }
            words.append(string(folded[index..<end]))
        }
        return words
    }

    private static func wordAfter(_ folded: Scalars, _ position: Int) -> String? {
        var index = position
        while index < folded.count, !isAlphanumeric(folded[index]), folded[index] != "%" {
            if folded[index] == "\n" { return nil }
            index += 1
        }
        let start = index
        if index < folded.count, folded[index] == "%" { return "%" }
        while index < folded.count, isAlphanumeric(folded[index]) { index += 1 }
        return index > start ? string(folded[start..<index]) : nil
    }

    private struct Candidate {
        var value: String
        var start: Int
        var confidence: LoginConfidence
    }

    private static func yearLike(_ value: String) -> Bool {
        value.count == 4 && value.allSatisfy(\.isASCII) && value.allSatisfy(\.isNumber) && (1900...2099).contains(Int(value) ?? 0)
    }

    private static func confidence(_ haystack: Haystack, start: Int, end: Int, standalone: Bool) -> LoginConfidence? {
        let inSubject = start < haystack.subjectLength
        var best: LoginConfidence?
        for keyword in haystack.keywords {
            var level: LoginConfidence?
            if keyword.end <= start {
                let gap = start - keyword.end
                if gap <= nearBefore, haystack.newlines(keyword.end, start) <= 4 {
                    level = .high
                } else if gap <= nearWide {
                    level = .medium
                }
            } else if keyword.start >= end {
                let gap = keyword.start - end
                if gap <= nearAfter, haystack.newlines(end, keyword.start) <= 1 {
                    level = .high
                } else if gap <= nearWide {
                    level = .medium
                }
            }
            // A code in the subject only counts with a keyword in the subject itself; the body, with its own.
            if let current = level, inSubject != (keyword.start < haystack.subjectLength) { level = min(current, .medium) }
            if let level, best.map({ level > $0 }) ?? true { best = level }
        }
        if best == nil, standalone, haystack.hasSubjectKeyword, !inSubject { best = .low }
        return best
    }

    private static func candidates(_ haystack: Haystack) -> [Candidate] {
        let chars = haystack.chars
        let all = runs(chars)
        var out: [Candidate] = []
        var index = 0
        while index < all.count {
            let run = all[index]
            let start = run.start
            var end = run.end
            var consumed = 1
            var value = string(chars[start..<end])

            if index + 1 < all.count {
                let next = all[index + 1]
                let gap = next.start - run.end
                let separatorOK = gap == 1 && (chars[run.end] == " " || chars[run.end] == "-")
                let firstLength = run.end - run.start
                let secondLength = next.end - next.start
                if separatorOK, firstLength == 3 || firstLength == 4, firstLength == secondLength,
                   !(chars[run.start..<run.end].allSatisfy(isASCIIAlpha) || chars[next.start..<next.end].allSatisfy(isASCIIAlpha)) {
                    let thirdGlued = next.end + 1 < chars.count && isSeparator(chars[next.end]) && isASCIIAlnum(chars[next.end + 1])
                    let beforeGlued = start >= 2 && isSeparator(chars[start - 1]) && isASCIIAlnum(chars[start - 2])
                    if !thirdGlued, !beforeGlued {
                        value = string(chars[start..<run.end]) + string(chars[next.start..<next.end])
                        end = next.end
                        consumed = 2
                    }
                }
            }
            index += consumed

            guard acceptValue(value), neighboursOK(chars, start, end), !rejectedByWords(haystack, start, end, value) else { continue }
            let lineStart = (chars[..<start].lastIndex(of: "\n")).map { $0 + 1 } ?? 0
            let lineEnd = (chars[end...].firstIndex(of: "\n")) ?? chars.count
            let standalone = chars[lineStart..<lineEnd].filter(isASCIIAlnum).count == value.unicodeScalars.filter(isASCIIAlnum).count
            guard let level = confidence(haystack, start: start, end: end, standalone: standalone) else { continue }
            guard looksLikeACode(haystack, start: start, end: end, value: value) else { continue }
            // Years only count when the keyword is right next to them.
            if yearLike(value), level != .high { continue }
            let compact = value.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
            out.append(Candidate(value: compact, start: start, confidence: level))
        }
        return out
    }

    /// Length (4 to 8) and make-up: numbers, or letters with at least one digit.
    private static func acceptValue(_ value: String) -> Bool {
        let compact = value.unicodeScalars.filter(isASCIIAlnum)
        return (4...8).contains(compact.count) && compact.contains(where: isASCIIDigit)
    }

    /// Characters glued to the candidate: dates, times, amounts, URLs, e-mails, versions.
    private static func neighboursOK(_ chars: Scalars, _ start: Int, _ end: Int) -> Bool {
        let previous = start >= 1 ? chars[start - 1] : nil
        let next = end < chars.count ? chars[end] : nil
        let beforePrevious = start >= 2 ? chars[start - 2] : nil
        let afterNext = end + 1 < chars.count ? chars[end + 1] : nil
        if let previous, "$€£¥#/\\_+@=&?".unicodeScalars.contains(previous) { return false }
        if let previous, let beforePrevious, ":,.-".unicodeScalars.contains(previous), isASCIIAlnum(beforePrevious) { return false }
        if let next, "%/\\_@+=".unicodeScalars.contains(next) { return false }
        if let next, let afterNext, ":,.-".unicodeScalars.contains(next), isASCIIAlnum(afterNext) { return false }
        return true
    }

    private static func rejectedByWords(_ haystack: Haystack, _ start: Int, _ end: Int, _ value: String) -> Bool {
        let before = wordsBefore(haystack.folded, start, 3)
        if before.contains(where: notACodeBefore.contains) { return true }
        if let first = before.first, currencyBefore.contains(first) { return true }
        let after = wordAfter(haystack.folded, end)
        if let after, notACodeAfter.contains(after) { return true }
        if yearLike(value) {
            let nearMonth = before.first.map(months.contains) == true
                || ((before.count > 1 && (before[1] == "de" || before[1] == "of")) && (before.count > 2 && months.contains(before[2])))
                || after.map(months.contains) == true
            let copyright = start > 0 && haystack.chars[max(start - 2, 0)..<start].contains("©")
            if nearMonth || copyright { return true }
        }
        return false
    }

    // MARK: - Links

    private static func textURLs(_ text: String) -> [URL] {
        var out: [URL] = []
        var rest = Substring(text)
        while let found = rest.range(of: "http") {
            let tail = rest[found.lowerBound...]
            if tail.hasPrefix("http://") || tail.hasPrefix("https://") {
                let end = tail.firstIndex { $0.isWhitespace || "<>\"')]".contains($0) } ?? tail.endIndex
                var candidate = tail[..<end]
                while let last = candidate.last, ".,;!".contains(last) { candidate = candidate.dropLast() }
                if let url = URL(string: String(candidate)), url.host != nil { out.append(url) }
                rest = tail.dropFirst(max(tail.distance(from: tail.startIndex, to: end), 4))
            } else {
                rest = tail.dropFirst(4)
            }
        }
        return out
    }

    private static func longToken(_ segment: String) -> Bool {
        let valid = segment.unicodeScalars.allSatisfy { isASCIIAlnum($0) || "-_.~%=".unicodeScalars.contains($0) }
        guard valid else { return false }
        let length = segment.unicodeScalars.count
        let hasDigit = segment.unicodeScalars.contains(where: isASCIIDigit)
        let hasLetter = segment.unicodeScalars.contains(where: isASCIIAlpha)
        return length >= 32 || (length >= 20 && hasDigit && hasLetter)
    }

    private static func hasLongToken(_ components: URLComponents) -> Bool {
        let segments = components.percentEncodedPath.split(separator: "/").map(String.init)
        if segments.contains(where: longToken) { return true }
        return (components.queryItems ?? []).contains { item in
            guard let value = item.value else { return false }
            if longToken(value) { return true }
            return value.unicodeScalars.count >= 16 && value.unicodeScalars.contains(where: isASCIIDigit)
                && value.unicodeScalars.allSatisfy { isASCIIAlnum($0) || "-_.".unicodeScalars.contains($0) }
        }
    }

    private static func linkConfidence(_ url: URL, _ haystack: Haystack) -> LoginConfidence? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let query = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let lower = (components.percentEncodedPath + query).lowercased()
        let whole = (components.host ?? "").lowercased() + lower
        if linkExcluded.contains(where: whole.contains) { return nil }
        let strong = strongLinkHints.contains(where: lower.contains)
        let hinted = strong || linkHints.contains(where: lower.contains)
        guard hinted, hasLongToken(components), haystack.hasAnyKeyword else { return nil }
        return strong && haystack.hasSubjectKeyword ? .high : .medium
    }
}

extension LoginCodeDetector {
    // MARK: - Sender

    /// "Name <a@b.c>" or "a@b.c" to ("a", "b.c") in lower case.
    private static func addressParts(_ sender: String) -> (local: String, domain: String)? {
        var address = sender
        if let open = sender.lastIndex(of: "<"), let close = sender.lastIndex(of: ">"), open < close {
            address = String(sender[sender.index(after: open)..<close])
        }
        let pieces = address.lowercased().trimmingCharacters(in: .whitespaces).split(separator: "@", omittingEmptySubsequences: false)
        guard pieces.count == 2 else { return nil }
        return (String(pieces[0]), String(pieces[1]))
    }

    /// CI and repository notification senders (GitHub Actions, GitLab pipelines, ...): their mail carries commit ids, not codes.
    static func isNotificationBot(_ sender: String) -> Bool {
        guard let parts = addressParts(sender) else { return false }
        guard botDomains.contains(where: { parts.domain.contains($0) }) else { return false }
        if parts.domain == "github.com" { return botLocalParts.contains(parts.local) }
        return true
    }

    private static func subjectIsCodeMail(_ subject: String) -> Bool {
        let folded = String(String.UnicodeScalarView(subject.unicodeScalars.map(fold)))
        return subjectCodePhrases.contains { folded.contains($0) }
    }

    /// True when a keyword or label (code, OTP, PIN) sits right before the candidate: "code: 5A3F9C", "verification code is 123456".
    private static func isLabeled(_ haystack: Haystack, start: Int) -> Bool {
        let words = wordsBefore(haystack.folded, start, 2)
        if let first = words.first {
            if labelWords.contains(first) { return true }
            if copulas.contains(first), words.count > 1, labelWords.contains(words[1]) { return true }
        }
        return haystack.keywords.contains { keyword in
            guard keyword.end <= start, start - keyword.end <= 4 else { return false }
            return haystack.chars[keyword.end..<start].allSatisfy { $0 == " " || $0 == ":" || $0 == "-" }
        }
    }

    /// A keyword within a few words of the candidate on the same line.
    private static func hasStrongContext(_ haystack: Haystack, start: Int, end: Int) -> Bool {
        haystack.keywords.contains { keyword in
            let gap = keyword.end <= start ? start - keyword.end : keyword.start - end
            guard keyword.end <= start || keyword.start >= end, gap <= 40 else { return false }
            return haystack.newlines(min(keyword.end, start), max(keyword.end, start)) == 0
                && haystack.newlines(min(keyword.start, end), max(keyword.start, end)) == 0
        }
    }

    /// Commit ids, run numbers and other identifiers look like codes. They count only when an OTP label comes right before.
    private static func looksLikeACode(_ haystack: Haystack, start: Int, end: Int, value: String) -> Bool {
        let compact = value.unicodeScalars.filter(isASCIIAlnum)
        let hasLetter = compact.contains(where: isASCIIAlpha)
        let labeled = isLabeled(haystack, start: start)
        if labeled { return true }
        // Letters among the digits: only with a real OTP phrase close by.
        if hasLetter, !hasStrongContext(haystack, start: start, end: end) { return false }
        // 7 to 8 hex characters with a letter and a digit: a short git commit id.
        if hasLetter, compact.count >= 7, compact.allSatisfy({ isASCIIDigit($0) || "abcdefABCDEF".unicodeScalars.contains($0) }) {
            return false
        }
        if wordsBefore(haystack.folded, start, 2).contains(where: identifierBefore.contains) { return false }
        // A token in parentheses or brackets closing the subject: "Fix the thing (536b922)".
        if start < haystack.subjectLength, start >= 1, haystack.chars[start - 1] == "(" || haystack.chars[start - 1] == "[",
           end < haystack.chars.count, haystack.chars[end] == ")" || haystack.chars[end] == "]" {
            return false
        }
        return true
    }
}
