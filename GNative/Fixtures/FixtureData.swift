import Foundation
import GNCore

/// Fictional content for `FixtureDataSource`.
enum FixtureData {
    typealias Record = FixtureDataSource.Record

    static func date(daysAgo: Int, hour: Int, minute: Int) -> Date {
        let calendar = FixtureDataSource.calendar
        let base = calendar.startOfDay(for: FixtureDataSource.now)
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: base) ?? base
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    static func accounts(for scenario: FixtureDataSource.Scenario) -> [RailAccount] {
        let base = [
            RailAccount(id: FixtureDataSource.personal, name: "Personal", email: "lia@personal.example"),
            RailAccount(id: FixtureDataSource.nodo, name: "Nodo", email: "lia@nodo.example"),
            RailAccount(id: FixtureDataSource.atelier, name: "Atelier", email: "lia@atelier.example"),
        ]
        guard scenario == .manyAccounts else { return base }
        return [
            RailAccount(id: base[0].id, name: base[0].name, email: base[0].email, unread: 2),
            RailAccount(id: base[1].id, name: base[1].name, email: base[1].email, unread: 38),
            RailAccount(id: base[2].id, name: base[2].name, email: base[2].email, unread: 0, connection: .signInExpired),
            RailAccount(id: AccountID("fixture-dune"), name: "Dune", email: "lia@dune.example", unread: 4),
            RailAccount(id: AccountID("fixture-kiln"), name: "Kiln", email: "lia@kiln.example", unread: 0, connection: .syncing),
            RailAccount(id: AccountID("fixture-meadow"), name: "Meadow", email: "lia@meadow.example", unread: 130),
            RailAccount(id: AccountID("fixture-harbor"), name: "Harbor", email: "lia@harbor.example", unread: 1),
            RailAccount(id: AccountID("fixture-quill"), name: "Quill", email: "lia@quill.example", unread: 12),
            RailAccount(id: AccountID("fixture-ember"), name: "Ember", email: "lia@ember.example", unread: 0),
            RailAccount(id: AccountID("fixture-vale"), name: "Vale", email: "lia@vale.example", unread: 7),
        ]
    }

    static func labels() -> [AccountID: [SidebarLabel]] {
        let personal = FixtureDataSource.personal
        let nodo = FixtureDataSource.nodo
        let atelier = FixtureDataSource.atelier
        return [
            personal: [
                SidebarLabel(id: "apt", accountID: personal, name: "Apartment hunt", colorHex: "#FF6A4D", isFavorite: true),
                SidebarLabel(id: "family", accountID: personal, name: "Family", colorHex: "#FF9447"),
                SidebarLabel(id: "receipts", accountID: personal, name: "Receipts", colorHex: "#A58BFF"),
                SidebarLabel(id: "travel", accountID: personal, name: "Travel", colorHex: "#3CC8C8"),
            ],
            nodo: [
                SidebarLabel(id: "clients", accountID: nodo, name: "Clients", colorHex: "#5AA2FF"),
                SidebarLabel(id: "fintrix", accountID: nodo, name: "Fintrix", colorHex: "#4FD17A", depth: 1),
                SidebarLabel(id: "lumen", accountID: nodo, name: "Lumen", colorHex: "#A58BFF", depth: 1),
                SidebarLabel(id: "hiring", accountID: nodo, name: "Hiring", colorHex: "#F5B83D"),
                SidebarLabel(id: "incidents", accountID: nodo, name: "Incidents", colorHex: "#FF6A4D"),
                SidebarLabel(id: "invoices", accountID: nodo, name: "Invoices", colorHex: "#3CC8C8"),
                SidebarLabel(id: "oncall", accountID: nodo, name: "On-call", colorHex: "#F27CB1"),
                SidebarLabel(id: "releases", accountID: nodo, name: "Releases", colorHex: "#A3B1C6"),
                SidebarLabel(id: "newsletters", accountID: nodo, name: "Newsletters", colorHex: "#7C8CFF"),
            ],
            atelier: [
                SidebarLabel(id: "logos", accountID: atelier, name: "Logos", colorHex: "#E8CF3A"),
                SidebarLabel(id: "moodboards", accountID: atelier, name: "Moodboards", colorHex: "#C77DFF"),
                SidebarLabel(id: "invoices", accountID: atelier, name: "Invoices", colorHex: "#4FD1A1"),
                SidebarLabel(id: "prospects", accountID: atelier, name: "Prospects", colorHex: "#FF6F91"),
                SidebarLabel(id: "archive", accountID: atelier, name: "Past clients", colorHex: "#A3B1C6"),
            ],
        ]
    }

    /// Chained builder for one fictional conversation.
    struct Item {
        var record: Record

        func count(_ value: Int) -> Item { with { $0.row.messageCount = value } }
        func unread() -> Item { with { $0.row.isUnread = true } }
        func attach() -> Item { with { $0.row.hasAttachment = true } }
        func star() -> Item { with { $0.row.isStarred = true; $0.boxes.insert(.starred) } }
        func pin() -> Item { with { $0.row.isPinned = true } }
        func auto() -> Item { with { $0.row.isAutomatic = true } }
        func code(_ value: String) -> Item { with { $0.row.code = value } }
        func draft() -> Item { with { $0.row.isDraft = true } }
        func snoozed(_ until: Date) -> Item { with { $0.row.snoozedUntil = until } }
        func scheduled(_ at: Date) -> Item { with { $0.row.scheduledAt = at } }
        func important() -> Item { with { $0.isImportant = true } }
        func labels(_ ids: String...) -> Item { with { $0.labelIDs = Set(ids) } }
        func boxes(_ values: SystemMailbox...) -> Item { with { $0.boxes = Set(values) } }

        private func with(_ change: (inout Record) -> Void) -> Item {
            var copy = self
            change(&copy.record)
            return copy
        }
    }

    /// Account from the id prefix: `p-` Personal, `n-` Nodo, `a-` Atelier.
    private static func item(_ id: String, _ sender: String, _ subject: String, _ snippet: String, _ at: Date) -> Item {
        let account: AccountID
        switch id.prefix(2) {
        case "p-": account = FixtureDataSource.personal
        case "n-": account = FixtureDataSource.nodo
        default: account = FixtureDataSource.atelier
        }
        let row = ThreadRow(key: ThreadKey(accountID: account, threadID: id), senderName: sender, subject: subject, snippet: snippet, date: at)
        return Item(record: Record(row: row, boxes: [.inbox]))
    }

    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date { date(daysAgo: day, hour: hour, minute: minute) }

    static func records() -> [Record] {
        let items = personalItems() + nodoItems() + atelierItems()
        return items.map(\.record)
    }

    private static func personalItems() -> [Item] {
        [
            item("p-viewing", "Marina Sales", "Viewing confirmed: Rua Harmonia 412", "Saturday 10:30", at(0, 9, 12)).count(3).attach().labels("apt"),
            item("p-code", "Pixwave", "Your sign-in code", "", at(0, 8, 20)).code("482 913").auto(),
            item("p-bank", "Nubank", "Your December statement is ready", "Due Dec 28", at(1, 18, 2)).unread().auto().labels("receipts"),
            item("p-dad", "Dad", "Christmas lunch", "Bring the pudim. Aunt Célia confirmed.", at(1, 11, 15)).count(2).labels("family"),
            item("p-flight", "LATAM Airlines", "Check-in open: GRU → FLN", "LA3314, Dec 23 at 07:40", at(2, 14, 5)).unread().auto().labels("travel"),
            item("p-docs", "Marina Sales", "Rua Harmonia 412: documents checklist", "", at(5, 10, 30))
                .boxes(.snoozed).labels("apt").snoozed(at(-1, 8, 0)),
            item("p-docs2", "Marina Sales", "Rua Harmonia 412: documents checklist", "Bring an ID and pay stubs", at(6, 16, 2))
                .boxes(.allMail).labels("apt"),
            item("p-sent", "To Marina Sales", "Re: Pinheiros options, Harmonia first", "", at(6, 9, 5)).count(2).boxes(.sent),
            item("p-dad2", "Dad", "Re: the Harmonia place", "", at(9, 20, 0)).count(4).boxes(.allMail).labels("family"),
            item("p-spam", "Prize Desk", "You may already have won", "", at(1, 3, 3)).boxes(.spam).auto(),
        ]
    }

    private static func nodoItems() -> [Item] {
        [
            item("n-roadmap", "Tomás Rey", "Q1 roadmap: your cut by Tuesday", "Two items unowned", at(0, 8, 47)).unread().important(),
            item("n-pr", "GitHub", "[nodo/api] Fix token refresh race", "ana-b approved", at(0, 8, 20)).count(4).unread().auto(),
            item("n-linear", "Linear", "5 issues assigned to you", "API-412, API-409, API-398", at(1, 14, 30)).unread().auto(),
            item("n-vercel", "Vercel", "Deploy failed: nodo-dashboard", "Build exited with code 1", at(1, 10, 12)).auto().labels("releases"),
            item("n-incident", "Ana Bessa", "Incident review: webhook delays", "Timeline attached", at(2, 11, 34))
                .count(6).attach().star().pin().labels("incidents").important(),
            item("n-cal", "Google Calendar", "Invitation: Q1 planning, Mon 10:00", "Tomás Rey invited you", at(2, 9, 0)).auto(),
            item("n-contract", "Rui Lobo", "Re: Contract renewal, Fintrix", "Legal is fine with clause 7", at(3, 18, 20))
                .count(3).attach().labels("clients", "fintrix"),
            item("n-sentry", "Sentry", "12 new errors in nodo-api", "TokenExpiredError in refresh.ts", at(3, 7, 40)).auto().labels("oncall"),
            item("n-offsite", "Tomás Rey", "Offsite dates", "Feb 9 to 11 works for most", at(4, 15, 12)).count(2),
            item("n-notion", "Notion", "Weekly digest: 14 pages updated", "API guidelines, On-call", at(4, 8, 0)).auto().labels("newsletters"),
            item("n-hiring", "Clara Mota", "Hiring: backend candidate debrief", "Strong on systems", at(5, 12, 5)).attach().labels("hiring"),
        ]
    }

    private static func atelierItems() -> [Item] {
        [
            item("a-logo", "Joana Prado", "Re: Logo round 2", "Option B, can the mark sit tighter?", at(0, 7, 58)).count(2).unread().attach().labels("logos"),
            item("a-spam", "Prize Desk", "You may already have won", "", at(1, 3, 3)).boxes(.spam).labels("SPAM").auto(),
            item("a-stripe", "Stripe", "Payout of R$ 6.400,00 is on its way", "Arrives Dec 22", at(1, 9, 40)).auto().labels("invoices"),
            item("a-invoice", "Joana Prado", "Invoice #031 paid", "Sent via Pix this morning, thanks!", at(2, 16, 30)).labels("invoices"),
            item("a-scheduled", "To Joana Prado", "Invoice #032", "", at(0, 6, 0)).boxes(.sent).labels("invoices").scheduled(at(-1, 8, 0)),
            item("a-draft", "To Joana Prado", "Logo round 3: tighter mark", "", at(0, 9, 55)).boxes(.drafts).labels("logos").draft(),
            item("a-mood", "Joana Prado", "Mood board: Harmonia palette", "", at(20, 13, 0)).boxes(.allMail).labels("moodboards"),
        ]
    }
}
