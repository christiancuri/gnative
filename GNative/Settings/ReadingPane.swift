import GNCore
import GNDesign
import SwiftUI

struct ReadingPane: View {
    let model: SettingsModel

    var body: some View {
        SettingsColumns {
            SettingsGroup(title: "Reading") {
                GNSettingsCard {
                    PopupRow(
                        title: "Mark Messages Read",
                        hint: "When you select an unread conversation.",
                        selection: model.binding(\.reading.markRead),
                        label: \.settingsTitle
                    )
                    SwitchRow(title: "Organize by conversation", hint: "Turn off to list one row per message.",
                        isOn: model.binding(\.general.groupIntoConversations))
                    marked(1, PopupRow(title: "Conversation Order", selection: model.binding(\.reading.conversationOrder), label: \.settingsTitle))
                    PopupRow(title: "Open Attachments In", selection: model.binding(\.reading.openAttachmentsIn), label: \.settingsTitle)
                }
            }
            SettingsGroup(title: "Appearance") {
                GNSettingsCard {
                    PopupRow(
                        title: "Message appearance in Dark Mode",
                        hint: "Automatic keeps plain mail on the dark theme and puts heavily designed mail on a light card.",
                        selection: model.binding(\.reading.messageDarkMode),
                        label: \.settingsTitle
                    )
                }
            }
            SettingsGroup(title: "Remote Content and Trackers") {
                GNSettingsCard {
                    marked(2, SwitchRow(
                        title: "Prevent remote images from loading automatically",
                        hint: "Images load by default. Messages in Spam always block them; turn this on to block them everywhere.",
                        isOn: model.binding(\.reading.preventRemoteImages)))
                    SwitchRow(
                        title: "Prevent tracking when viewing messages",
                        hint: "Blocks common trackers that may notify the sender when you view their message.",
                        isOn: model.binding(\.reading.preventTracking)
                    )
                    marked(3, SwitchRow(
                        title: "Show tracker count",
                        hint: "Shows how many trackers were blocked in a message.",
                        isOn: model.binding(\.reading.showTrackerCount)
                    ))
                }
            }
            SettingsGroup(title: "Sender Images") {
                GNSettingsCard {
                    marked(4, SwitchRow(
                        title: "Show sender logos",
                        hint: "Shows a company’s logo next to its emails. gnative looks it up on the sender’s own domain, "
                            + "never on a third-party service, and only when mail arrives. Contact photos always show.",
                        isOn: model.binding(\.reading.showSenderLogos)
                    ))
                }
            }
        } trailing: {
            SettingsGroup(title: "A message with these settings") {
                PreviewPanel { NumberedMessagePreview(settings: model.preferences.app.reading,
                    newestLast: model.preferences.app.reading.conversationOrder == .oldestFirst) }
            }
        }
    }

    /// A row with the marker that points at its place in the preview.
    private func marked(_ number: Int, _ row: some View) -> some View {
        row.overlay(alignment: .trailing) { NumberBadge(number: number).padding(.trailing, 88) }
    }
}

/// A fictional message with the four things the settings change, numbered like the controls.
private struct NumberedMessagePreview: View {
    let settings: ReadingPreferences
    let newestLast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                glyph.frame(width: 28, height: 28)
                Text("Skyline Air").font(GNFont.control).fontWeight(.bold)
                Text("Your booking").font(GNFont.control).foregroundStyle(GNToken.text3.color)
                Spacer()
                Text("Dec 9").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
                NumberBadge(number: 1)
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 4) {
                    glyph.frame(width: 28, height: 28)
                    NumberBadge(number: 4).opacity(settings.showSenderLogos ? 1 : 0.35)
                }
                PreviewCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Skyline Air").font(GNFont.control).fontWeight(.bold)
                            Spacer()
                            Text(newestLast ? "Thu" : "Mon").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                        }
                        if settings.preventTracking && settings.showTrackerCount {
                            HStack(spacing: 6) {
                                Label("2 trackers blocked", systemImage: "checkmark.shield").font(GNFont.hint).foregroundStyle(GNToken.ok.color)
                                    .padding(.horizontal, 8).frame(height: 24)
                                    .background(GNToken.bgSurface.color, in: RoundedRectangle(cornerRadius: GNRadius.chip + 4, style: .continuous))
                                NumberBadge(number: 3)
                            }
                        }
                        Text("Check-in is open for GRU → FLN. Flight SA3314 leaves Dec 23 at 07:40.")
                            .font(GNFont.control).foregroundStyle(GNToken.text.color).fixedSize(horizontal: false, vertical: true)
                        imagePlaceholder
                        Text(settings.preventRemoteImages ? "Remote image, blocked until you load it" : "Remote image, loaded when you opened the message")
                            .font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                    }
                    .foregroundStyle(GNToken.text.color)
                }
            }
        }
    }

    private var glyph: some View {
        Image(systemName: "airplane").font(.system(size: 12)).foregroundStyle(GNToken.text2.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(GNToken.bgHover.color, in: Circle())
            .accessibilityHidden(true)
    }

    private var imagePlaceholder: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous)
                .fill(LinearGradient(colors: [GNToken.accN.color.opacity(settings.preventRemoteImages ? 0.12 : 0.55),
                    GNToken.accP.color.opacity(settings.preventRemoteImages ? 0.12 : 0.45)], startPoint: .top, endPoint: .bottom))
                .frame(height: 96)
                .overlay {
                    Image(systemName: settings.preventRemoteImages ? "photo.badge.exclamationmark" : "photo")
                        .font(.system(size: 22)).foregroundStyle(GNToken.text2.color)
                }
            NumberBadge(number: 2).padding(6)
        }
    }
}
