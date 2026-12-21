import AppKit
import Foundation
import GNCore
import GNWeb

/// Fictional conversations for the reader (SW-32). People, companies and addresses are made up; `.example` is a
/// reserved domain. Images are drawn here (gradients), never real photos. SW-33 replaces this with GNStore.
struct FixtureConversationProvider: ConversationProviding {
    enum Failure: Error { case unreadable }

    /// Thread ids that fail to load ("Couldn’t read this conversation.").
    var failing: Set<String> = []
    var delay: Duration = .milliseconds(120)

    func conversation(for key: ThreadKey) async throws -> ConversationContent {
        try? await Task.sleep(for: delay)
        if failing.contains(key.threadID) { throw Failure.unreadable }
        return FixtureConversations.content(for: key)
    }
}

enum FixtureConversations {
    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date { FixtureData.date(daysAgo: day, hour: hour, minute: minute) }

    private static let me: [AccountID: ConversationParticipant] = [
        FixtureDataSource.personal: ConversationParticipant(name: "Lia Duarte", email: "lia@personal.example", isMe: true),
        FixtureDataSource.nodo: ConversationParticipant(name: "Lia Duarte", email: "lia@nodo.example", isMe: true),
        FixtureDataSource.atelier: ConversationParticipant(name: "Lia Duarte", email: "lia@atelier.example", isMe: true),
    ]

    private static let marina = ConversationParticipant(name: "Marina Sales", email: "marina@harmoniaimoveis.example")
    private static let ana = ConversationParticipant(name: "Ana Bessa", email: "ana@nodo.example")
    private static let rui = ConversationParticipant(name: "Rui Lobo", email: "rui@nodo.example")
    private static let tomas = ConversationParticipant(name: "Tomás Rey", email: "tomas@nodo.example")
    private static let clara = ConversationParticipant(name: "Clara Mota", email: "clara@nodo.example")
    private static let joana = ConversationParticipant(name: "Joana Prado", email: "joana@prado-studio.example")

    private static func accountName(_ id: AccountID) -> String {
        id == FixtureDataSource.personal ? "Personal" : id == FixtureDataSource.nodo ? "Nodo" : "Atelier"
    }

    /// Conversation of a fixture thread; threads without a hand-written one get a single message from the list row.
    static func content(for key: ThreadKey) -> ConversationContent {
        switch key.threadID {
        case "p-viewing": viewing(key)
        case "n-incident": incident(key)
        case "n-contract": contract(key)
        case "a-logo": logo(key)
        case "a-spam": spam(key)
        case "p-code": codes(key, ages: [120])
        case "p-codes": codes(key, ages: [26 * 60, 11 * 60, 90])
        default: synthesized(key)
        }
    }

    // MARK: Hand-written

    private static func viewing(_ key: ThreadKey) -> ConversationContent {
        let lia = me[key.accountID] ?? ConversationParticipant(name: "Lia Duarte", email: "lia@personal.example", isMe: true)
        let body = """
        <p>Hi Lia,</p><p>Confirmed for Saturday, Dec 26 at 10:30. The owner will be there to answer questions about the renovation.</p>\
        <p>Two things before you come: bring an ID and your last three pay stubs, and note that the condo fee went up to R$ 780 this month. \
        I attached three photos I took yesterday and the draft contract.</p><p>Marina</p>
        """
        let attachments = [
            ConversationAttachment(id: "a1", filename: "living-room.png", byteCount: 960_000, mimeType: "image/png", previewData: FixtureImages.png(seed: 0)),
            ConversationAttachment(id: "a2", filename: "kitchen.png", byteCount: 1_010_000, mimeType: "image/png", previewData: FixtureImages.png(seed: 1)),
            ConversationAttachment(id: "a3", filename: "balcony.png", byteCount: 930_000, mimeType: "image/png", previewData: FixtureImages.png(seed: 2)),
            ConversationAttachment(id: "a4", filename: "contrato-minuta.pdf", byteCount: 212_000, mimeType: "application/pdf"),
        ]
        let messages = [
            ConversationMessage(
                id: "v1", sender: marina, to: [lia], date: at(1, 16, 40),
                html: "<p>The 2-bedroom on Rua Harmonia is back on the market. Want me to book a viewing?</p>",
                plainText: "The 2-bedroom on Rua Harmonia is back on the market. Want me to book a viewing?",
                snippet: "The 2-bedroom on Rua Harmonia is back on the market."
            ),
            ConversationMessage(
                id: "v2", sender: lia, to: [marina], date: at(1, 17, 5),
                html: "<p>Great. Can we see it Saturday morning?</p>", plainText: "Great. Can we see it Saturday morning?"
            ),
            ConversationMessage(
                id: "v3", sender: marina, to: [lia], date: at(0, 9, 12), html: body,
                plainText: "Hi Lia, Confirmed for Saturday, Dec 26 at 10:30.", attachments: attachments
            ),
        ]
        return ConversationContent(
            key: key, subject: "Viewing confirmed: Rua Harmonia 412", accountName: "Personal",
            labels: [ConversationChip(id: "apt", title: "Apartment hunt", colorHex: "#FF6A4D")], messages: messages,
            suggestions: ["10:30 works, see you there.", "Can we make it 11:00?"], meName: lia.name, meEmail: lia.email
        )
    }

    private static let incidentLines: [(ConversationParticipant, String)] = [
        (ana, "Webhook deliveries look slow since the deploy. Anyone else?"),
        (rui, "Seeing it too. p95 went from 1.2s to 9s around 14:05."),
        (tomas, "Is it customer-facing? Two accounts asked in support."),
        (ana, "Yes, retries are piling up. Pulling the queue metrics now."),
        (clara, "Do we need to page on-call or can it wait for the morning?"),
        (rui, "Page. The queue age is past 20 minutes."),
        (ana, "Queue worker is stuck on token refresh. Restarting it."),
        (rui, "Restart did not help; same lock again."),
        (tomas, "Drafting a status note for the two accounts."),
        (ana, "Found it: refresh holds a lock while it calls out. Patch incoming."),
        (rui, "Reviewing the patch now."),
        (ana, "PR is up, ana-b approved on my side."),
        (clara, "Staging looks clean with the patch."),
        (rui, "Merged and deployed. Watching the queue."),
        (tomas, "Queue is draining, 6 minutes behind and falling."),
        (ana, "All caught up. No events were lost."),
        (rui, "Good. We should write this up properly."),
        (tomas, "I can draft the customer note if someone owns the timeline."),
        (ana, "I will own the timeline."),
        (clara, "Adding the Sentry breadcrumbs to the doc."),
        (tomas, "Customer note is drafted, waiting on the timeline."),
        (rui, "Agree on the retry cap. I'd also alert at 5 min queue age."),
        (ConversationParticipant(name: "Lia Duarte", email: "lia@nodo.example", isMe: true), "I can own the dashboard change, draft by Monday."),
    ]

    private static func incident(_ key: ThreadKey) -> ConversationContent {
        let lia = me[FixtureDataSource.nodo] ?? incidentLines[incidentLines.count - 1].0
        var messages: [ConversationMessage] = []
        for (offset, line) in incidentLines.enumerated() {
            // 23 scripted messages, from Dec 2 through Dec 15; the last message is Dec 16.
            let day = 16 - Int((Double(offset) * 13.0 / 22.0).rounded())
            messages.append(ConversationMessage(
                id: "i\(offset + 1)", sender: line.0, to: [line.0.isMe ? ana : lia], date: at(day, 9 + offset % 8, (offset * 7) % 60),
                html: "<p>\(line.1)</p>", plainText: line.1
            ))
        }
        let lastBody = """
        <p>Thanks both. Final notes and the timeline are attached.</p><p>On Dec 16 between 14:05 and 15:42 BRT, webhook deliveries were delayed by up to 38 \
        minutes after a queue worker deadlocked on token refresh. No events were lost.</p>\
        <ol><li>Lia: queue-age panel and a 5 min alert, due Dec 22</li><li>Rui: cap retries at 6 with jitter, due Dec 23</li>\
        <li>Ana: publish the customer note on Monday</li></ol>
        """
        messages.append(ConversationMessage(
            id: "i24", sender: ana, to: [lia, rui], date: at(2, 11, 34), html: lastBody, plainText: "Thanks both. Final notes and the timeline are attached.",
            attachments: [ConversationAttachment(id: "t1", filename: "incident-1216-timeline.pdf", byteCount: 184_000, mimeType: "application/pdf")]
        ))
        return ConversationContent(
            key: key, subject: "Incident review: Dec 16 webhook delays", accountName: "Nodo",
            labels: [ConversationChip(id: "incidents", title: "Incidents", colorHex: "#FF6A4D")], messages: messages,
            suggestions: ["Thanks, that works.", "Can you share the dashboard link?"], meName: lia.name, meEmail: lia.email
        )
    }

    private static func contract(_ key: ThreadKey) -> ConversationContent {
        let lia = me[FixtureDataSource.nodo] ?? rui
        let messages = [
            ConversationMessage(
                id: "c1", sender: lia, to: [rui], date: at(4, 10, 2),
                html: "<p>Rui, can you check clause 7 on the Fintrix renewal before Friday?</p>",
                plainText: "Rui, can you check clause 7 on the Fintrix renewal before Friday?"
            ),
            ConversationMessage(
                id: "c2", sender: rui, to: [lia], date: at(3, 15, 40),
                html: "<p>On it. Legal has the draft; I will send my notes tonight.</p>", plainText: "On it. Legal has the draft; I will send my notes tonight."
            ),
            ConversationMessage(
                id: "c3", sender: rui, to: [lia], date: at(3, 18, 20),
                html: "<p>Legal is fine with clause 7. One change on the notice period: 60 days instead of 90. Redline attached.</p>",
                plainText: "Legal is fine with clause 7.",
                attachments: [ConversationAttachment(id: "c-1", filename: "fintrix-renewal-redline.pdf", byteCount: 301_000, mimeType: "application/pdf")]
            ),
        ]
        return ConversationContent(
            key: key, subject: "Re: Contract renewal, Fintrix", accountName: "Nodo",
            labels: [
                ConversationChip(id: "clients", title: "Clients", colorHex: "#5AA2FF"),
                ConversationChip(id: "fintrix", title: "Fintrix", colorHex: "#4FD17A"),
            ],
            messages: messages, suggestions: ["Sounds good, thanks.", "60 days is fine."], meName: lia.name, meEmail: lia.email
        )
    }

    /// A newsletter-like message with an inline (cid) logo, a remote hero image and a tracking pixel: remote images load, the pixel stays blocked.
    private static func logo(_ key: ThreadKey) -> ConversationContent {
        let lia = me[FixtureDataSource.atelier] ?? joana
        let html = """
        <div style="max-width:560px"><p><img src="cid:mark@atelier.example" width="64" height="64" alt="Mark"></p>\
        <p>Hi Lia,</p><p>Option B with the tighter mark is attached to the board. I put the three lockups side by side so you can compare how \
        the mark sits next to the wordmark.</p>\
        <p><img src="https://assets.prado-studio.example/board/round-2-lockups.png" width="560" alt="Lockups"></p>\
        <p>Can the mark sit a bit tighter on the small sizes? <a href="https://prado-studio.example/board/round-2">Open the board</a></p>\
        <p>Joana</p><img src="https://news.prado-studio.list-manage.com/track/open.php?u=1" width="1" height="1" alt=""></div>
        """
        let messages = [
            ConversationMessage(
                id: "l1", sender: lia, to: [joana], date: at(1, 18, 10),
                html: "<p>Round 2 looks great. Option B for me; can we see the small sizes?</p>",
                plainText: "Round 2 looks great. Option B for me; can we see the small sizes?"
            ),
            ConversationMessage(
                id: "l2", sender: joana, to: [lia], date: at(0, 7, 58), html: html,
                plainText: "Option B, can the mark sit tighter?", snippet: "Option B, can the mark sit tighter?",
                attachments: [ConversationAttachment(id: "l-1", filename: "round-2-lockups.pdf", byteCount: 1_450_000, mimeType: "application/pdf")],
                inline: ["mark@atelier.example": InlineResource(data: FixtureImages.png(seed: 3, size: 128), mimeType: "image/png")],
                isUnread: true
            ),
        ]
        return ConversationContent(
            key: key, subject: "Re: Logo round 2", accountName: "Atelier",
            labels: [ConversationChip(id: "logos", title: "Logos", colorHex: "#E8CF3A")], messages: messages,
            suggestions: ["Will do, thanks.", "Can we talk tomorrow?"], meName: lia.name, meEmail: lia.email
        )
    }

    /// A fictitious Spam thread with a remote image and a tracking pixel: remote content stays blocked here.
    private static func spam(_ key: ThreadKey) -> ConversationContent {
        let lia = me[key.accountID] ?? joana
        let sender = ConversationParticipant(name: "Prize Desk", email: "desk@prizes.example")
        let html = """
        <div style="max-width:560px"><p>Congratulations, Lia!</p><p>Open the picture below to see your fictional reward.</p>\
        <p><img src="https://assets.prizes.example/reward.png" width="560" alt="Reward"></p>\
        <img src="https://news.prizes.list-manage.com/track/open.php?u=2" width="1" height="1" alt=""></div>
        """
        let message = ConversationMessage(
            id: "sp1", sender: sender, to: [lia], date: at(1, 3, 3), html: html, plainText: "Congratulations, Lia!", snippet: "Congratulations, Lia!"
        )
        return ConversationContent(
            key: key, subject: "You may already have won", accountName: "Atelier", mailbox: "Spam", labelIDs: [SystemLabel.spam],
            messages: [message], suggestions: [], meName: lia.name, meEmail: lia.email
        )
    }

    /// Sign-in codes from one fictional sender, oldest first; `ages` are seconds before the fixture clock.
    private static func codes(_ key: ThreadKey, ages: [Int]) -> ConversationContent {
        let lia = me[key.accountID] ?? ConversationParticipant(name: "Lia Duarte", email: "lia@personal.example", isMe: true)
        let sender = ConversationParticipant(name: "Acme Accounts", email: "no-reply@accounts.acme.example")
        let values = ["604917", "338201", "811523"]
        let messages = ages.enumerated().map { index, age in
            let code = values[index % values.count]
            let text = "Your Acme verification code is \(code). It expires in 10 minutes."
            return ConversationMessage(
                id: "c\(index)", sender: sender, to: [lia], date: FixtureDataSource.now.addingTimeInterval(-TimeInterval(age)),
                html: "<p>\(text)</p>", plainText: text, isUnread: index == ages.count - 1, loginCode: code
            )
        }
        return ConversationContent(
            key: key, subject: "Your Acme verification code", accountName: "Personal", messages: messages, suggestions: [],
            meName: lia.name, meEmail: lia.email
        )
    }

    private static func synthesized(_ key: ThreadKey) -> ConversationContent {
        let record = FixtureData.records().first { $0.row.key == key }
        let row = record?.row
        let lia = me[key.accountID] ?? ConversationParticipant(name: "Lia Duarte", email: "lia@personal.example", isMe: true)
        let name = (row?.senderName ?? "Sender").replacingOccurrences(of: "To ", with: "")
        let handle = name.lowercased().filter { $0.isLetter }
        let sender = ConversationParticipant(name: name, email: "\(handle)@example.example")
        let text = [row?.snippet ?? "", "Sent from a fictional mailbox for the reader fixtures."].filter { !$0.isEmpty }.joined(separator: " ")
        let message = ConversationMessage(
            id: "s1", sender: sender, to: [lia], date: row?.date ?? at(1, 9, 0), html: "<p>\(text)</p>", plainText: text, isUnread: row?.isUnread ?? false
        )
        let labelIDs = record?.labelIDs ?? []
        let labels = FixtureData.labels()[key.accountID, default: []].filter { labelIDs.contains($0.id) }
            .map { ConversationChip(id: $0.id, title: $0.name, colorHex: $0.colorHex) }
        return ConversationContent(
            key: key, subject: row?.subject ?? "Conversation", accountName: accountName(key.accountID), labels: labels, messages: [message],
            snoozedUntil: row?.snoozedUntil, suggestions: ["Thanks!", "Got it."], meName: lia.name, meEmail: lia.email
        )
    }
}

/// Gradient pictures for thumbnails and inline images (fictional, no photos).
enum FixtureImages {
    private static let palettes: [(NSColor, NSColor)] = [
        (NSColor(srgbRed: 0.93, green: 0.80, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.55, green: 0.38, blue: 0.24, alpha: 1)),
        (NSColor(srgbRed: 0.78, green: 0.90, blue: 0.80, alpha: 1), NSColor(srgbRed: 0.24, green: 0.48, blue: 0.38, alpha: 1)),
        (NSColor(srgbRed: 0.72, green: 0.82, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.45, green: 0.36, blue: 0.30, alpha: 1)),
        (NSColor(srgbRed: 0.98, green: 0.82, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.85, green: 0.35, blue: 0.20, alpha: 1)),
    ]

    @MainActor static func pngOnMain(seed: Int, size: Int) -> Data {
        let pair = palettes[seed % palettes.count]
        let pixels = size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels * 3 / 2, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let rect = NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)
        NSGradient(starting: pair.0, ending: pair.1)?.draw(in: rect, angle: 70)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.width * 0.55, y: rect.height * 0.5, width: rect.height * 0.5, height: rect.height * 0.5)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    static func png(seed: Int, size: Int = 224) -> Data {
        // AppKit drawing is main-thread work; fixtures are built on demand from `@MainActor` capture code or from the
        // provider's task, so hop synchronously when we are not on it.
        if Thread.isMainThread { return MainActor.assumeIsolated { pngOnMain(seed: seed, size: size) } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { pngOnMain(seed: seed, size: size) } }
    }
}
