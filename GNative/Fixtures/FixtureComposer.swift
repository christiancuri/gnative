import Foundation
import GNCore
import GNWeb

/// Fictional composer data: senders, signatures, templates and contacts. Nothing here is real.
enum FixtureComposer {
    static let userName = "Lia Duarte"

    /// Each account with its address, plus one alias on Atelier.
    static func senders(for accounts: [RailAccount]) -> [ComposerSender] {
        var result: [ComposerSender] = []
        for account in accounts {
            result.append(ComposerSender(accountID: account.id, accountName: account.name, name: userName, email: account.email))
            if account.id == FixtureDataSource.atelier {
                result.append(
                    ComposerSender(accountID: account.id, accountName: account.name, name: "Atelier Studio", email: "studio@atelier.example", isAlias: true)
                )
            }
        }
        return result
    }

    static func signatures(for accounts: [RailAccount]) -> [AccountID: [ComposerSignature]] {
        var result: [AccountID: [ComposerSignature]] = [:]
        for account in accounts {
            result[account.id] = [
                ComposerSignature(id: "\(account.id.rawValue)-full", name: account.name, html: "<div><b>\(userName)</b><br>\(account.name)</div>"),
                ComposerSignature(id: "\(account.id.rawValue)-short", name: "Short", html: "<div>\(userName)</div>"),
            ]
        }
        return result
    }

    static func defaultSignatures(for accounts: [RailAccount]) -> [AccountID: String] {
        Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, "\($0.id.rawValue)-full") })
    }

    static let templates: [ComposerTemplate] = [
        ComposerTemplate(
            id: "intro", name: "Intro call", subject: "Intro: {{ from.first_name }} and {{ recipient.first_name }}",
            bodyHTML: "<div>Hi {{ recipient.first_name | there }},</div><div><br></div><div>Do you have 20 minutes this week for an intro call?</div>"
        ),
        ComposerTemplate(
            id: "follow-up", name: "Follow up", subject: nil,
            bodyHTML: "<div>Hi {{ recipient.first_name | there }},</div><div><br></div><div>Following up on my note from {{ now.date_long }}. Any news?</div>"
        ),
        ComposerTemplate(
            id: "proof", name: "Proof approval", subject: "Proof for approval",
            bodyHTML: "<div>Hi {{ recipient.first_name | there }},</div><div><br></div>"
                + "<div>The proof is attached. Please confirm by {{ custom.Deadline | Friday }}.</div>"
        ),
    ]

    static let people: [EmailAddress] = [
        EmailAddress(name: "Tomás Reis", email: "tomas@nodo.example"),
        EmailAddress(name: "Marta Lins", email: "marta@prado.example"),
        EmailAddress(name: "Ana Moreira", email: "ana@nodo.example"),
        EmailAddress(name: "Gráfica Prado", email: "orders@prado.example"),
        EmailAddress(name: "Rui Tavares", email: "rui@kiln.example"),
    ]

    static let attachments = [
        ComposerAttachment(id: "f1", filename: "prado-logo-r3.pdf", byteCount: 1_400_000, mimeType: "application/pdf"),
        ComposerAttachment(id: "f2", filename: "stamp-18mm.png", byteCount: 86_000, mimeType: "image/png"),
    ]
}

struct FixtureContacts: ContactSuggesting {
    func suggestions(matching query: String, limit: Int) async -> [ContactSuggestion] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return [] }
        let found = FixtureComposer.people.filter { $0.displayName.lowercased().contains(needle) || $0.email.contains(needle) }
        return found.prefix(limit).enumerated().map { index, person in
            ContactSuggestion(name: person.name, email: person.email, source: .contacts, score: Int64(100 - index))
        }
    }
}
