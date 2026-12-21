import GNCore
import GNDesign
import SwiftUI

struct ListPane: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.xl) {
            SettingsGroup(title: "Swipe actions") { SwipePreview(model: model) }
            SettingsColumns {
                SettingsGroup(title: "List") {
                    GNSettingsCard {
                        PopupRow(
                            title: "Next Selection",
                            hint: model.preferences.app.list.nextSelection.help,
                            selection: model.binding(\.list.nextSelection),
                            label: \.settingsTitle
                        )
                        PopupRow(title: "List Style", selection: model.binding(\.appearance.listDensity), label: \.settingsTitle)
                    }
                }
                SettingsGroup(title: "Sidebar") {
                    GNSettingsCard { SwitchRow(title: "Show “More” Sections", isOn: model.binding(\.list.showMoreSections)) }
                }
            } trailing: {
                SettingsGroup(title: "Mailbox Badges") {
                    GNSettingsCard {
                        BadgeRow(symbol: "star", title: "Starred", hint: "Show count", count: 4, isOn: model.binding(\.list.showCountForStarred))
                        BadgeRow(symbol: "square.and.pencil", title: "Drafts", hint: "Show count", count: 2, isOn: model.binding(\.list.showCountForDrafts))
                        BadgeRow(symbol: "exclamationmark.circle", title: "Spam", hint: "Show unread count", count: 12,
                            isOn: model.binding(\.list.showUnreadCountForSpam))
                    }
                }
            }
        }
    }
}

private struct BadgeRow: View {
    let symbol: String
    let title: String
    let hint: String
    let count: Int
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: GNSpacing.m) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(GNToken.text2.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Text(hint).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            Spacer()
            Text("\(count)").font(GNFont.counter).foregroundStyle(GNToken.text2.color)
                .padding(.horizontal, 7).frame(height: 20)
                .background(GNToken.bgHover.color, in: Capsule())
                .opacity(isOn ? 1 : 0.4)
            Color.clear.frame(width: 0, height: 0).settingsSwitch($isOn, label: title)
        }
        .padding(.horizontal, GNSpacing.l)
        .padding(.vertical, GNSpacing.s)
        .frame(minHeight: GNSize.settingsRow + 14)
    }
}

/// An example row with the four swipe actions on its edges: short swipe next to the row, long swipe beyond it.
private struct SwipePreview: View {
    let model: SettingsModel

    var body: some View {
        PreviewPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Swipe right reveals", systemImage: "arrow.right").labelStyle(TrailingIconLabelStyle())
                    Spacer()
                    Label("Swipe left reveals", systemImage: "arrow.left")
                }
                .font(GNFont.control)
                .foregroundStyle(GNToken.text2.color)
                HStack(alignment: .top, spacing: 6) {
                    column(model.binding(\.list.secondaryLeftEdgeSwipe), long: true)
                    column(model.binding(\.list.leftEdgeSwipe), long: false)
                    sampleRow
                    column(model.binding(\.list.rightEdgeSwipe), long: false)
                    column(model.binding(\.list.secondaryRightEdgeSwipe), long: true)
                }
            }
        }
    }

    private func column(_ selection: Binding<SwipeKind>, long: Bool) -> some View {
        VStack(spacing: 8) {
            slot(selection, long: long)
            Text(long ? "Long swipe" : "Short swipe").font(GNFont.control).foregroundStyle(GNToken.text3.color)
        }
    }

    private func slot(_ selection: Binding<SwipeKind>, long: Bool) -> some View {
        let kind = selection.wrappedValue
        return Menu {
            ForEach(SwipeKind.allCases, id: \.self) { option in
                Button(option.settingsTitle) { selection.wrappedValue = option }
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: kind.symbol).font(.system(size: 20))
                HStack(spacing: 4) {
                    Text(kind.settingsTitle).font(GNFont.control)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(long ? GNToken.text.color : GNToken.onBtn.color)
            .frame(width: 100, height: 68)
            .background(long ? Color.clear : GNToken.btn.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
            .overlay {
                if long {
                    RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous)
                        .strokeBorder(GNToken.text3.color, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(long ? "Long swipe action" : "Short swipe action")
        .accessibilityValue(kind.settingsTitle)
    }

    private var sampleRow: some View {
        HStack(spacing: 12) {
            Text("JP").font(.system(size: 12, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                .frame(width: 34, height: 34).background(GNToken.accA.color, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Joana Prado").font(GNFont.senderRead)
                    Spacer()
                    Text("Thu").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                }
                HStack(spacing: 8) {
                    Text("Invoice #031 paid").font(GNFont.control)
                    Text("Sent via Pix, thanks!").font(GNFont.control).foregroundStyle(GNToken.text3.color)
                }
                .lineLimit(1)
            }
        }
        .foregroundStyle(GNToken.text.color)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(GNToken.border.color))
        .accessibilityHidden(true)
    }
}

/// Text first, symbol after.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon }
    }
}
