import SwiftUI

/// Rail column specimens of HANDOFF-3 §2.4 (`Rail · Many Accounts, Counters and Sign-in`).
struct RailStates: View {
    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            specimen("Many accounts", "“All accounts” stays pinned at the top; Draft with AI and Settings at the bottom. The accounts scroll between them.") {
                AccountSpool(.all(all), isActive: true, unread: 120)
                AccountSpool(.account(.sampleTomato, initial: "P"), unread: 2)
                AccountSpool(.account(.sampleBlue, initial: "N"), unread: 38)
                AccountSpool(.account(.sampleCitron, initial: "A"))
                AccountSpool(.account(.sampleGreen, initial: "D"), unread: 4)
                AccountSpool(.account(.sampleViolet, initial: "K"))
                AccountSpool(.account(.samplePink, initial: "M"), unread: 130)
            }
            specimen("Counters", "SF Mono 10 on an 18 px pill, bottom right. 1 to 99, then “99+”; no pill at zero.") {
                AccountSpool(.all(all), unread: 45)
                AccountSpool(.account(.sampleTomato, initial: "P"), unread: 2)
                AccountSpool(.account(.sampleBlue, initial: "N"), isActive: true, unread: 38)
                AccountSpool(.account(.sampleCitron, initial: "A"))
                AccountSpool(.add)
            }
            specimen("Sign-in expired", "45%, dashed danger ring and a “!” pill instead of the count.") {
                AccountSpool(.all(all), unread: 7)
                AccountSpool(.account(.sampleTomato, initial: "P"), unread: 2)
                AccountSpool(.account(.sampleBlue, initial: "N"), status: .signInExpired)
                AccountSpool(.account(.sampleCitron, initial: "A"), unread: 1)
                AccountSpool(.add)
            }
            specimen("Syncing and offline", "First sync: an arc in the account colour runs around the spool. Offline: every spool at 60%.") {
                AccountSpool(.all(all), unread: 3)
                AccountSpool(.account(.sampleTomato, initial: "P"), unread: 2)
                AccountSpool(.account(.sampleGreen, initial: "D"), status: .syncing)
                AccountSpool(.account(.sampleBlue, initial: "N"), status: .offline, unread: 1)
                AccountSpool(.add)
            }
        }
    }

    private var all: [AccountTint] { [.sampleTomato, .sampleBlue, .sampleCitron] }

    private func specimen<Content: View>(_ title: String, _ note: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) { content() }
                .padding(.vertical, 12)
                .frame(width: GNSize.rail)
                .background(GNToken.bgRail.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
                Text(note).font(GNFont.hint).foregroundStyle(GNToken.text2.color)
            }
            .frame(width: 190, alignment: .leading)
        }
    }
}

/// The 16 account colours with the measured contrast of each variant.
struct PaletteGrid: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(150), spacing: 12), count: 4), alignment: .leading, spacing: 14) {
            ForEach(AccountPalette.entries) { entry in
                let report = AccountContrast.report(for: entry.tint)
                VStack(alignment: .leading, spacing: 6) {
                    AccountSpool(.account(entry.tint, initial: String(entry.name.prefix(1))))
                        .frame(width: GNSize.rail, height: GNSize.spool + 6)
                    Text(entry.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                    Text("\(entry.tint.darkHex) / \(entry.tint.lightHex)").font(GNFont.mono).foregroundStyle(GNToken.text2.color)
                    Group {
                        Text(String(format: "3:1  %.1f / %.1f", report.darkObject, report.lightObject))
                        Text(String(format: "4.5:1  %.1f / %.1f", report.darkText, report.lightText))
                    }
                    .font(GNFont.mono)
                    .foregroundStyle(report.passes ? GNToken.ok.color : GNToken.danger.color)
                }
            }
        }
        .frame(width: 660, alignment: .leading)
    }
}

struct ToastSamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GNToast("Archived “Quarterly plan”", tint: .sampleBlue, actionTitle: "Undo", shortcut: "⌘Z")
            GNToast("Sending in 4 s", tint: .sampleBlue, actionTitle: "Undo", countdown: 0.6)
            GNToast("Message sent", tint: .sampleBlue)
            GNToast("Couldn’t send the message.", tint: .sampleBlue, actionTitle: "Retry")
        }
        .padding(.bottom, 12)
    }
}

struct MenuSample: View {
    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 0) {
                GNMenuItem("Mark as Unread", systemImage: "envelope.badge", isHighlighted: true)
                GNMenuItem("Mark as Important", systemImage: "exclamationmark.2")
                GNMenuItem("Report Spam", systemImage: "exclamationmark.octagon")
                GNMenuDivider()
                GNMenuItem("Trash", systemImage: "trash", shortcut: "⌫", isDestructive: true)
            }
            .frame(width: 230)
            .gnOverlaySurface()
            GNSettingsCard {
                GNSettingsRow("Notifications", hint: "Banner for new mail") {
                    Toggle("", isOn: .constant(true)).toggleStyle(GNSwitchStyle(tint: .sampleBlue)).labelsHidden()
                }
                GNSettingsRow("Badge") {
                    Toggle("", isOn: .constant(false)).toggleStyle(GNSwitchStyle()).labelsHidden()
                }
            }
            .frame(width: 300)
        }
    }
}

#Preview("Catalog · dark") { KitCatalogContent(scheme: .dark) }
#Preview("Catalog · light") { KitCatalogContent(scheme: .light) }
