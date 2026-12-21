import GNCore
import GNDesign
import SwiftUI

/// One account's page: identity, thread colour, where it shows, notifications and signature, on a timeline in the account colour.
struct AccountPageView: View {
    let model: SettingsModel
    let account: RailAccount
    @State private var signatures: [Signature] = []
    @State private var reauthenticating = false

    private var tint: AccountTint { model.tint(for: account.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.l) {
            if account.connection == .signInExpired { signInBanner }
            TimelineSection(symbol: nil, initial: account.initial, title: "Identity", tint: tint) {
                GNSettingsCard {
                    GNSettingsRow("Description") {
                        SettingsTextField(
                            placeholder: "Description",
                            text: Binding(
                                get: { model.preferences.account(account.id).description ?? account.name },
                                set: { value in model.preferences.setAccount(account.id) { $0.description = value.isEmpty ? nil : value } }
                            ),
                            width: 280
                        )
                    }
                    GNSettingsRow("Address") { Text(account.email).font(GNFont.control).foregroundStyle(GNToken.text2.color).textSelection(.enabled) }
                }
            }
            TimelineSection(symbol: "paintpalette", title: "Thread colour", tint: tint) { ThreadColourCard(model: model, account: account) }
            TimelineSection(symbol: "eye", title: "Where it shows", tint: tint) { WhereItShows(tint: tint, initial: account.initial) }
            TimelineSection(symbol: "bell", title: "Notifications", tint: tint) {
                GNSettingsCard {
                    GNSettingsRow("Notify me about") {
                        HStack(spacing: 8) {
                            GNPopup(selection: model.binding(account.id, \.notify), options: NotifyScope.allCases.map { .init($0.settingsTitle, value: $0) })
                            GNPopup(selection: model.binding(account.id, \.sound),
                                options: NotificationSound.allCases.map { .init($0.settingsTitle == "Default" ? "Default sound" : "No sound", value: $0) })
                            Button("Preview") { NotificationSoundPlayer.preview(model.preferences.account(account.id).sound) }
                                .buttonStyle(GNSecondaryButtonStyle())
                        }
                    }
                }
            }
            TimelineSection(symbol: "signature", title: "Signature", tint: tint, isLast: true) {
                GNSettingsCard {
                    GNSettingsRow("Signature for new messages") { signaturePicker(model.binding(account.id, \.newMessageSignatureID)) }
                    GNSettingsRow("Signature for replies") { signaturePicker(model.binding(account.id, \.replySignatureID)) }
                }
            }
        }
        .task { signatures = await model.services.library.signatures() }
    }

    private func signaturePicker(_ selection: Binding<String?>) -> some View {
        HStack(spacing: 8) {
            GNPopup(
                selection: selection,
                options: [.init("None", value: nil)] + signatures.map { .init($0.name, value: Optional($0.id)) }
            )
            Button("Edit") {
                model.select(.all)
                model.appPane = .writing
            }
            .buttonStyle(GNSecondaryButtonStyle())
        }
    }

    private var signInBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(GNToken.danger.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("Google needs you to sign in again.").font(GNFont.control).fontWeight(.bold).foregroundStyle(GNToken.text.color)
                Text("Sign in again to keep syncing \(account.email).").font(GNFont.hint).foregroundStyle(GNToken.text2.color)
            }
            Spacer()
            Button("Sign in again") {
                reauthenticating = true
                Task {
                    try? await model.services.accounts.reauthenticate(account.id)
                    reauthenticating = false
                }
            }
            .buttonStyle(GNPrimaryButtonStyle())
            .disabled(reauthenticating)
        }
        .padding(GNSpacing.m)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.danger.color.opacity(0.6)))
    }
}

/// A section on the account's timeline: an icon on the line in the account colour, a title and the content.
private struct TimelineSection<Content: View>: View {
    let symbol: String?
    var initial: String?
    let title: String
    let tint: AccountTint
    var isLast = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: GNSpacing.l) {
            VStack(spacing: 6) {
                ZStack {
                    if let initial {
                        Text(initial).font(.system(size: 13, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                            .frame(width: 32, height: 32).background(tint.color, in: Circle())
                    } else if let symbol {
                        Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint.color)
                            .frame(width: 32, height: 32).background(GNToken.bgRaised.color, in: Circle())
                    }
                }
                if !isLast { Rectangle().fill(tint.color).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 32)
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color).frame(height: 32, alignment: .leading)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, isLast ? 0 : GNSpacing.m)
        }
    }
}

/// The 16 colours as mini spools, the custom colour as a 17th and, open, the hue strip with hex and "Use Colour".
private struct ThreadColourCard: View {
    let model: SettingsModel
    let account: RailAccount
    @State private var customOpen = SettingsCaptureFlags.customColourOpen
    @State private var hue = 190.0
    @State private var hex = "#3FA7D6"

    private var tint: AccountTint { model.tint(for: account.id) }
    private var paletteName: String? { AccountPalette.name(of: tint) }
    private var hexIsValid: Bool { HexColor.isValid(hex) }

    var body: some View {
        GNSettingsCard {
            VStack(alignment: .leading, spacing: GNSpacing.l) {
                HStack(alignment: .top, spacing: GNSpacing.xl) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 0), count: 9), alignment: .leading, spacing: 8) {
                        ForEach(AccountPalette.entries) { entry in swatch(entry) }
                        customSwatch
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(paletteName ?? "Custom").font(GNFont.title).foregroundStyle(GNToken.text.color)
                        Text("\(tint.darkHex) dark").font(GNFont.mono).foregroundStyle(GNToken.text2.color)
                        Text("\(tint.lightHex) light").font(GNFont.mono).foregroundStyle(GNToken.text2.color)
                        Text("Each colour has a darker twin for the light theme.").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if customOpen { customEditor }
            }
            .padding(GNSpacing.l)
        }
    }

    private func swatch(_ entry: AccountPalette.Entry) -> some View {
        let selected = tint == entry.tint
        return AccountSpool(.account(entry.tint, initial: ""))
            .frame(width: 76, height: 50)
            .scaleEffect(0.62)
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(GNToken.text.color, lineWidth: selected ? 2 : 0).frame(width: 40, height: 40))
            .contentShape(Rectangle())
            .onTapGesture { model.colors.setTint(entry.tint, for: account.id.rawValue) }
            .help(entry.name)
            .accessibilityElement()
            .accessibilityLabel(entry.name)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var customSwatch: some View {
        Image(systemName: "eyedropper")
            .font(.system(size: 14))
            .foregroundStyle(GNToken.text2.color)
            .frame(width: 34, height: 34)
            .overlay(Circle().strokeBorder(GNToken.text3.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(GNToken.text.color, lineWidth: paletteName == nil ? 2 : 0).frame(width: 40, height: 40))
            .contentShape(Rectangle())
            .onTapGesture { customOpen.toggle() }
            .help("Custom colour")
            .accessibilityElement()
            .accessibilityLabel("Custom colour")
            .accessibilityAddTraits(.isButton)
    }

    private var previewColor: Color {
        guard let normal = HexColor.normalize(hex), let rgb = GNRGB(hex: normal) else { return GNToken.text3.color }
        return Color(nsColor: rgb.nsColor)
    }

    private var customEditor: some View {
        HStack(spacing: GNSpacing.m) {
            Circle().fill(previewColor).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 6) {
                Text("Custom").font(GNFont.control).fontWeight(.bold).foregroundStyle(GNToken.text.color)
                HueStrip(hue: $hue)
                    .onChange(of: hue) { _, value in hex = HexColor.fromHue(value) }
            }
            SettingsTextField(placeholder: "#RRGGBB", text: $hex, mono: true, width: 100)
                .onChange(of: hex) { _, value in
                    if let degrees = HexColor.hue(of: value), HexColor.isValid(value), abs(degrees - hue) > 1 { hue = degrees }
                }
                .overlay(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous).strokeBorder(hexIsValid ? .clear : GNToken.danger.color))
            Button("Use Colour") {
                if let normal = HexColor.normalize(hex) { model.colors.setCustomColor(hex: normal, for: account.id.rawValue) }
            }
            .buttonStyle(GNPrimaryButtonStyle())
            .disabled(!hexIsValid)
        }
        .padding(GNSpacing.m)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
    }
}

/// The hue strip of the custom colour.
private struct HueStrip: View {
    @Binding var hue: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                LinearGradient(colors: stride(from: 0.0, through: 360,
                    by: 30).map { Color(nsColor: GNRGB(hex: HexColor.fromHue($0))?.nsColor ?? .gray) }, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 10).clipShape(Capsule())
                Circle().fill(Color(nsColor: GNRGB(hex: HexColor.fromHue(hue))?.nsColor ?? .gray)).frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .offset(x: width * CGFloat(hue / 360) - 10)
            }
            .frame(height: 20)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { hue = min(max(Double($0.location.x / width), 0), 1) * 360 })
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel("Hue")
        .accessibilityValue("\(Int(hue)) degrees")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hue = min(hue + 10, 360)
            case .decrement: hue = max(hue - 10, 0)
            @unknown default: break
            }
        }
    }
}

/// The colour on its six places, dark and light side by side (drawn with fixed colours for each theme).
private struct WhereItShows: View {
    let tint: AccountTint
    let initial: String

    var body: some View {
        GNSettingsCard {
            HStack(spacing: GNSpacing.l) {
                panel(.dark)
                panel(.light)
            }
            .padding(GNSpacing.m)
        }
    }

    private func panel(_ scheme: ColorScheme) -> some View {
        let accent = Color(nsColor: tint.rgb(for: scheme).nsColor)
        let onAccent = token(.onAcc, scheme)
        return VStack(alignment: .leading, spacing: 14) {
            Text(scheme == .dark ? "Dark" : "Light").font(GNFont.control).foregroundStyle(token(.text3, scheme))
            HStack(spacing: 12) {
                Text(initial).font(.system(size: 13, weight: .bold)).foregroundStyle(onAccent)
                    .frame(width: 34, height: 34).background(accent, in: Circle())
                ring(accent, scheme, filled: false)
                ring(accent, scheme, filled: true)
                HStack(spacing: 3) {
                    Rectangle().fill(accent).frame(width: 10, height: 2)
                    Circle().fill(token(.bgHover, scheme)).frame(width: 20, height: 20)
                    Rectangle().fill(accent).frame(width: 10, height: 2)
                }
                ZStack(alignment: .trailing) {
                    Capsule().fill(accent).frame(width: GNSize.switchWidth, height: GNSize.switchHeight)
                    Circle().fill(onAccent).frame(width: 18, height: 18).padding(.trailing, 2)
                }
                Spacer(minLength: 0)
                Text("Send").font(GNFont.control).fontWeight(.bold).foregroundStyle(onAccent)
                    .padding(.horizontal, 18).frame(height: 32).background(accent, in: Capsule())
            }
        }
        .padding(GNSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(token(.bgSurface, scheme), in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(token(.border, scheme)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
                "\(scheme == .dark ? "Dark" : "Light") theme: spool, unread ring, read ring, conversation line, switch and Send button in the account colour"
            )
    }

    private func ring(_ accent: Color, _ scheme: ColorScheme, filled: Bool) -> some View {
        Circle().fill(token(.bgRaised, scheme)).frame(width: 34, height: 34)
            .overlay(Circle().strokeBorder(accent, style: StrokeStyle(lineWidth: filled ? 1.5 : 3, dash: filled ? [3, 2] : [])))
    }
}
