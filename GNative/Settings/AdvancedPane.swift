import GNCore
import GNDesign
import SwiftUI

struct AdvancedPane: View {
    let model: SettingsModel
    @State private var usage: [CacheUsageItem] = []
    @State private var confirm: Maintenance?
    @State private var done: String?
    @Environment(Updater.self) private var updater: Updater?

    private var admin: any AccountAdmin { model.services.accounts }

    private enum Maintenance: Identifiable {
        case resetFavorites, resetCache
        var id: Self { self }
    }

    var body: some View {
        SettingsColumns {
            SettingsGroup(title: "Labs Features") {
                GNSettingsCard {
                    SwitchRow(
                        title: "Client-side Snoozing",
                        hint: "Labs features are still in development. Try them out and let us know if you have any feedback! "
                            + "Although the Gmail API doesn’t support snoozing messages, "
                            + "this client-side version allows you to snooze messages locally within the app.",
                        isOn: model.binding(\.advanced.clientSideSnoozing)
                    )
                }
            }
            SettingsGroup(title: "Cache") {
                GNSettingsCard {
                    SwitchRow(
                        title: "Adaptive Cache Management",
                        hint: "Automatically manage gnative’s cache, optimizing the balance of speed, locally-available messages, and disk space utilization.",
                        isOn: model.binding(\.advanced.adaptiveCacheManagement)
                    )
                    SwitchRow(
                        title: "Download Messages in the Background",
                        hint: "Reads the messages you have not opened yet in the background, so they are searchable and available offline. "
                            + "It only uses spare capacity, pauses while you scroll, and stops on low battery or in Low Power Mode.",
                        isOn: model.binding(\.advanced.downloadInBackground)
                    )
                    CacheUsageBar(usage: usage, accounts: model.accounts, tint: model.tint(for:))
                    GNSettingsRow("Reset Favorites") {
                        Button("Reset Favorites…") { confirm = .resetFavorites }.buttonStyle(GNSecondaryButtonStyle())
                    }
                    GNSettingsRow("Reset Cache") {
                        Button("Reset Cache…") { confirm = .resetCache }.buttonStyle(GNSecondaryButtonStyle())
                    }
                }
            }
        } trailing: {
            SettingsGroup(title: "Troubleshooting", footnote: done) {
                GNSettingsCard {
                    GNSettingsRow("Failed Actions") {
                        Button("Retry Failed User Actions") { run("Retrying failed actions.") { await admin.retryFailedActions() } }
                            .buttonStyle(GNSecondaryButtonStyle())
                    }
                    GNSettingsRow("Push") {
                        Button("Test Push Notifications") { run("Test notification requested.") { await admin.testPush() } }
                            .buttonStyle(GNSecondaryButtonStyle())
                    }
                    SwitchRow(title: "Verbose Logging", hint: "Logs more detail about sync. Never the content of your mail.",
                        isOn: model.binding(\.advanced.verboseLogging))
                }
            }
            SettingsGroup(title: "Updates") {
                GNSettingsCard {
                    PopupRow(title: "Software Updates", selection: model.binding(\.general.softwareUpdates), label: \.settingsTitle)
                    if let updater {
                        GNSettingsRow("Check for Updates", hint: updater.statusText()) {
                            Button("Check for Updates…") { updater.checkForUpdates() }
                                .buttonStyle(GNSecondaryButtonStyle())
                                .disabled(!updater.isAvailable)
                        }
                    }
                }
            }
        }
        .task {
            updater?.refresh()
            usage = await admin.cacheUsage()
        }
        .confirmationDialog(
            confirm == .resetCache ? "Reset the cache?" : "Reset favorites?",
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible
        ) {
            Button(confirm == .resetCache ? "Reset Cache" : "Reset Favorites", role: .destructive) { performReset() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirm == .resetCache
                ? "gnative deletes its local copy of your mail and downloads it again. Nothing is deleted from Google."
                : "The sidebar favorites go back to the standard list.")
        }
    }

    private func run(_ message: String, _ work: @escaping @MainActor () async -> Void) {
        Task { await work(); done = message }
    }

    private func performReset() {
        let kind = confirm
        confirm = nil
        Task {
            if kind == .resetCache {
                await admin.resetCache()
                usage = await admin.cacheUsage()
            } else {
                model.preferences.app.list.favorites = FavoriteMailbox.factory
                await admin.resetFavorites()
            }
        }
    }
}

/// "On this Mac": the total, a bar split by account in the account colours, and a legend.
private struct CacheUsageBar: View {
    let usage: [CacheUsageItem]
    let accounts: [RailAccount]
    let tint: (AccountID) -> AccountTint

    var body: some View {
        let items = accounts.compactMap { account in usage.first { $0.accountID == account.id }.map { (account, $0.bytes) } }
        let shares = ByteText.shares(items.map(\.1))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("On this Mac").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                Spacer()
                Text(ByteText.short(items.map(\.1).reduce(0, +))).font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(GNToken.text.color)
            }
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        RoundedRectangle(cornerRadius: 3).fill(tint(item.0.id).color)
                            .frame(width: max(proxy.size.width * shares[index] - 2, 2))
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            HStack(spacing: 16) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 6) {
                        Circle().fill(tint(item.0.id).color).frame(width: 9, height: 9)
                        Text(item.0.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                        Text(ByteText.short(item.1)).font(GNFont.mono).foregroundStyle(GNToken.text3.color)
                    }
                }
            }
        }
        .padding(GNSpacing.l)
        .accessibilityElement(children: .combine)
    }
}
