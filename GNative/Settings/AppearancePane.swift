import GNCore
import GNDesign
import SwiftUI

/// The colours of a token in one appearance, as plain colours (the thumbnails show both appearances at once).
func token(_ token: GNToken, _ scheme: ColorScheme) -> Color { Color(nsColor: token.rgb(for: scheme).nsColor) }

struct AppearancePane: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.xl) {
            SettingsGroup(title: "Theme") {
                ThemePicker(selection: model.binding(\.appearance.theme))
            }
            SettingsColumns {
                SettingsGroup(title: "Text Size") {
                    TextSizeCard(size: model.binding(\.appearance.textSize))
                }
            } trailing: {
                SettingsGroup(title: "Surfaces") {
                    GNSettingsCard {
                        SwitchRow(
                            title: "Keep sidebar dark",
                            hint: "The sidebar stays dark even when the app is light.",
                            isOn: model.binding(\.appearance.keepSidebarDark)
                        )
                        SwitchRow(title: "Use dark backgrounds for messages", isOn: model.binding(\.appearance.useDarkBackgroundsForMessages))
                    }
                }
            }
        }
    }
}

private struct ThemePicker: View {
    @Binding var selection: AppTheme

    var body: some View {
        GNSettingsCard {
            HStack(alignment: .top, spacing: GNSpacing.l) {
                ForEach(AppTheme.allCases, id: \.self) { theme in
                    VStack(alignment: .leading, spacing: 10) {
                        ThemeThumbnail(theme: theme)
                            .frame(height: 114)
                            .overlay(
                                RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous)
                                    .strokeBorder(selection == theme ? GNToken.text.color : .clear, lineWidth: 2)
                            )
                        HStack(spacing: 8) {
                            Image(systemName: selection == theme ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(selection == theme ? GNToken.text.color : GNToken.text3.color)
                            Text(theme.settingsTitle).font(GNFont.control).fontWeight(selection == theme ? .bold : .medium)
                                .foregroundStyle(GNToken.text.color)
                            if theme == .system {
                                Text("follows System Settings").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selection = theme }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(theme.settingsTitle)
                    .accessibilityAddTraits(selection == theme ? [.isButton, .isSelected] : .isButton)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(GNSpacing.l)
        }
    }
}

/// A miniature of the main window in a theme; "System" shows a light list over a dark reader like the mock.
struct ThemeThumbnail: View {
    let theme: AppTheme

    private var chrome: ColorScheme { theme == .dark ? .dark : .light }
    private var reader: ColorScheme { theme == .light ? .light : .dark }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 7) {
                ForEach([GNToken.accP, .accN, .accA], id: \.self) { Circle().fill(token($0, chrome)).frame(width: 7, height: 7) }
                Spacer()
            }
            .padding(.top, 14)
            .frame(width: 30)
            .background(token(.bgRail, chrome))
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(token(.text, chrome)).frame(width: 36, height: 7)
                ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(token(.text3, chrome).opacity(0.5)).frame(width: 30, height: 4) }
                Spacer()
            }
            .padding(10)
            .frame(width: 70, alignment: .leading)
            .background(token(.bgSide, chrome))
            VStack(alignment: .leading, spacing: 8) {
                ForEach([GNToken.accP, .accN, .accN, .accA, .accP], id: \.self) { tint in
                    HStack(spacing: 6) {
                        Circle().strokeBorder(token(tint, chrome), lineWidth: 2).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 3) {
                            RoundedRectangle(cornerRadius: 2).fill(token(.text2, chrome).opacity(0.7)).frame(width: 30, height: 3)
                            RoundedRectangle(cornerRadius: 2).fill(token(.text3, chrome).opacity(0.5)).frame(width: 40, height: 3)
                        }
                    }
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 80, alignment: .leading)
            .background(token(.bgSurface, chrome))
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(token(.text3, reader)).frame(width: 50, height: 4)
                RoundedRectangle(cornerRadius: 6).fill(token(.bgRaised, reader)).overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(token(.text2, reader)).frame(width: 60, height: 3)
                        RoundedRectangle(cornerRadius: 2).fill(token(.text3, reader)).frame(width: 70, height: 3)
                    }.padding(8)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(token(.bgSurface, reader))
        }
        .clipShape(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct TextSizeCard: View {
    @Binding var size: TextSize

    /// Scale of the preview row: step 1 is the standard 1.0.
    private var scale: CGFloat { 0.92 + 0.08 * CGFloat(size.step) }

    var body: some View {
        GNSettingsCard {
            VStack(alignment: .leading, spacing: GNSpacing.l) {
                HStack(spacing: 10) {
                    Text("A").font(.system(size: 12, weight: .medium)).foregroundStyle(GNToken.text2.color)
                    StepSlider(step: Binding(get: { size.step }, set: { size = TextSize($0) }), count: TextSize.steps)
                    Text("A").font(.system(size: 22, weight: .medium)).foregroundStyle(GNToken.text2.color)
                }
                PreviewPanel(padding: 10) {
                    HStack(spacing: 12) {
                        Text("TR").font(.system(size: 12 * scale, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                            .frame(width: 40, height: 40).background(GNToken.accN.color, in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Tomás Rey").font(.system(size: 13.5 * scale, weight: .bold))
                                Spacer()
                                Text("08:47").font(.system(size: 11 * scale, design: .monospaced)).foregroundStyle(GNToken.text2.color)
                            }
                            HStack(spacing: 8) {
                                Text("Q1 roadmap: your cut by Tuesday").font(.system(size: 13 * scale, weight: .semibold))
                                Text("Two items unowned").font(.system(size: 13 * scale)).foregroundStyle(GNToken.text3.color)
                            }
                            .lineLimit(1)
                        }
                    }
                    .foregroundStyle(GNToken.text.color)
                }
                Text("Size \(size.step + 1) of \(TextSize.steps). The list, the conversation and the composer all follow it.")
                    .font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            .padding(GNSpacing.l)
        }
    }
}

/// A slider with one mark per step.
struct StepSlider: View {
    @Binding var step: Int
    let count: Int

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let spacing = width / CGFloat(max(count - 1, 1))
            ZStack(alignment: .leading) {
                Capsule().fill(GNToken.bgHover.color).frame(height: 6)
                ForEach(0..<count, id: \.self) { index in
                    Circle().fill(GNToken.text3.color).frame(width: 4, height: 4).offset(x: spacing * CGFloat(index) - 2)
                }
                Circle().fill(GNToken.text.color).frame(width: 22, height: 22)
                    .offset(x: spacing * CGFloat(step) - 11)
                    .animation(.easeOut(duration: 0.12), value: step)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                step = min(max(Int((value.location.x / spacing).rounded()), 0), count - 1)
            })
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("Text Size")
        .accessibilityValue("\(step + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step = min(step + 1, count - 1)
            case .decrement: step = max(step - 1, 0)
            @unknown default: break
            }
        }
    }
}
