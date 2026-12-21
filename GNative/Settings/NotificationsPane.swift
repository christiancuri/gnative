import AppKit
import GNCore
import GNDesign
import SwiftUI

struct NotificationsPane: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.xl) {
            SettingsColumns {
                SettingsGroup(title: "Alerts") {
                    GNSettingsCard {
                        GNSettingsRow(
                            "Alerts",
                            hint: "Alerts stay on screen until you click them. Banners disappear by themselves after a few seconds. "
                                + "macOS decides how long, not gnative: choose the style for gnative in System Settings."
                        ) {
                            Button("Open Notification Settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(GNSecondaryButtonStyle())
                        }
                    }
                }
                SettingsGroup(title: "New Mail") {
                    GNSettingsCard {
                        SwitchRow(title: "Notify me about new mail", isOn: model.binding(\.notifications.enabled))
                        PopupRow(title: "Banner Action", selection: model.binding(\.notifications.bannerAction), label: \.settingsTitle)
                        soundRow
                        SwitchRow(title: "Show unread count in menu bar", isOn: model.binding(\.general.showUnreadCountInMenuBar))
                    }
                }
            } trailing: {
                SettingsGroup(title: "A banner with these settings", footnote: "The first button is the Banner Action.") {
                    PreviewPanel { BannerPreview(action: model.preferences.app.notifications.bannerAction) }
                }
            }
            SettingsGroup(title: "Accounts") {
                GNSettingsCard {
                    ForEach(model.accounts) { account in AccountNotificationRow(model: model, account: account) }
                }
            }
        }
    }

    private var soundRow: some View {
        GNSettingsRow("Sound", hint: "Custom: .aiff, .wav or .caf, up to 30 seconds.") {
            HStack(spacing: 8) {
                GNPopup(selection: model.binding(\.notifications.sound), options: NotificationSound.allCases.map { .init($0.settingsTitle, value: $0) })
                Button("Preview") { NotificationSoundPlayer.preview(model.preferences.app.notifications.sound) }
                    .buttonStyle(GNSecondaryButtonStyle())
            }
        }
    }
}

/// Plays the new-mail sound (the system "Glass" sound is the default one).
@MainActor
enum NotificationSoundPlayer {
    static func preview(_ sound: NotificationSound) {
        guard sound == .standard else { return }
        NSSound(named: "Glass")?.play()
    }
}

/// One account's line: dot, name and address, what to notify about and a switch in the account colour.
private struct AccountNotificationRow: View {
    let model: SettingsModel
    let account: RailAccount

    var body: some View {
        let scope = model.binding(account.id, \.notify)
        let isOn = Binding(
            get: { scope.wrappedValue != .none },
            set: { scope.wrappedValue = $0 ? (scope.wrappedValue == .none ? .all : scope.wrappedValue) : .none }
        )
        HStack(spacing: GNSpacing.m) {
            Circle().fill(model.tint(for: account.id).color).frame(width: 10, height: 10).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Text(account.email).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            Spacer()
            GNPopup(selection: scope, options: NotifyScope.allCases.map { .init($0.settingsTitle, value: $0) })
            Color.clear.frame(width: 0, height: 0).settingsSwitch(isOn, tint: model.tint(for: account.id), label: "Notifications for \(account.name)")
        }
        .padding(.horizontal, GNSpacing.l)
        .padding(.vertical, GNSpacing.s)
        .frame(minHeight: GNSize.settingsRow + 20)
    }
}

/// A notification banner with fictional content; the first button is the banner action.
struct BannerPreview: View {
    let action: BannerAction

    var body: some View {
        PreviewCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("TR").font(.system(size: 12, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                        .frame(width: 36, height: 36).background(GNToken.accN.color, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Tomás Rey").font(GNFont.control).fontWeight(.bold)
                            Spacer()
                            Text("now").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                        }
                        Text("Q1 roadmap: your cut by Tuesday").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                    }
                }
                HStack(spacing: 8) {
                    Label(action.settingsTitle, systemImage: action.symbol).font(GNFont.control).foregroundStyle(GNToken.onBtn.color)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(GNToken.btn.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                    Label("Reply", systemImage: "arrowshape.turn.up.left").font(GNFont.control)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .overlay(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous).strokeBorder(GNToken.border.color))
                }
                .foregroundStyle(GNToken.text.color)
            }
            .foregroundStyle(GNToken.text.color)
        }
    }
}
