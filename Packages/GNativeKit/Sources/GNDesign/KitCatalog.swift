import SwiftUI

/// The `Kit · Tokens and States` frame (HANDOFF §2) rebuilt from the real components, plus the
/// rail states of HANDOFF-3 §2.4 and the palette. Opened from the app's Debug menu
/// (`GNative/Debug/KitCatalogView.swift`) and rendered for the evidence captures.
public struct KitCatalogContent: View {
    public static let width: CGFloat = 1440

    private let scheme: ColorScheme

    public init(scheme: ColorScheme) {
        self.scheme = scheme
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            Text("Tokens and states").font(.system(size: 30, weight: .semibold)).foregroundStyle(GNToken.text.color)
            HStack(alignment: .top, spacing: 36) {
                KitSection("Colour tokens (dark / light)") { TokenTable().frame(width: 400) }
                VStack(alignment: .leading, spacing: 36) {
                    KitSection("Account ring on the sender avatar (thread list)") { RingStates() }
                    KitSection("Account rail") { RailBasics() }
                }
                .frame(width: 520)
                VStack(alignment: .leading, spacing: 36) {
                    KitSection("Controls") { ControlSamples() }
                    KitSection("Type (SF Pro, SF Mono)") { TypeSamples() }
                    KitSection("Conversation line (reader)") { LineSample() }
                }
                .frame(width: 340)
            }
            KitSection("Account rail: many accounts, counters, sign-in, syncing, offline") { RailStates() }
            HStack(alignment: .top, spacing: 36) {
                KitSection("Account colours (dark and light, contrast)") { PaletteGrid() }
                VStack(alignment: .leading, spacing: 24) {
                    KitSection("Toasts") { ToastSamples() }
                    KitSection("Menu and popover") { MenuSample() }
                }
            }
        }
        .padding(48)
        .frame(width: Self.width, alignment: .topLeading)
        .background(GNToken.bgSurface.color)
        .environment(\.colorScheme, scheme)
        .preferredColorScheme(scheme)
    }
}

struct KitSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text2.color)
            content
        }
    }
}

struct TokenTable: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(GNToken.allCases, id: \.self) { token in
                HStack(spacing: 10) {
                    swatch(token.darkHex)
                    swatch(token.lightHex)
                    Text(token.name).font(.system(size: 13, design: .monospaced)).foregroundStyle(GNToken.text.color)
                    Spacer()
                    Text("\(token.darkHex) / \(token.lightHex)").font(GNFont.mono).foregroundStyle(GNToken.text2.color)
                }
                .padding(.horizontal, 12)
                .frame(height: 27)
            }
        }
        .padding(.vertical, 4)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }

    private func swatch(_ hex: String) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color(nsColor: GNRGB(hex: hex)?.nsColor ?? .clear))
            .frame(width: 16, height: 16)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

struct RingStates: View {
    private let tints: [AccountTint] = [.sampleTomato, .sampleBlue, .sampleCitron]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(.unread, "Unread", "34 px disc, 25 px avatar, bold text")
            row(.read, "Read", "1.5 px ring, 26 px avatar, regular text")
            row(.draft, "Draft", "1.5 px dashed ring, Draft tag before the recipient")
            row(.automatic, "Automatic sender", "Neutral icon instead of a photo")
            row(.marked, "Marked", "Check on the account colour (multi-select)")
            selectedRow
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }

    private func row(_ state: SenderAvatarState, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(tints.enumerated()), id: \.offset) { _, tint in
                SenderAvatar(state, tint: tint, initials: "LD", gapColor: GNToken.bgRaised.color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color)
                Text(detail).font(GNFont.hint).foregroundStyle(GNToken.text2.color)
            }
        }
    }

    private var selectedRow: some View {
        HStack(spacing: 12) {
            SenderAvatar(.unread, tint: .sampleTomato, initials: "LD", gapColor: GNToken.bgRaised.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("Selected row").font(GNFont.title).foregroundStyle(GNToken.text.color)
                Text("bg-raised card, radius 9, plus a 16% wash of the account colour fading out at 60% of the width")
                    .font(GNFont.hint)
                    .foregroundStyle(GNToken.text2.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                GNToken.bgRaised.color
                LinearGradient(
                    stops: [.init(color: AccountTint.sampleTomato.color.opacity(0.16), location: 0), .init(color: .clear, location: 0.6)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
        )
        .overlay(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

struct RailBasics: View {
    var body: some View {
        let all: [AccountTint] = [.sampleTomato, .sampleBlue, .sampleCitron]
        HStack(alignment: .top, spacing: 0) {
            caption("All accounts, selected") { AccountSpool(.all(all), isActive: true) }
            caption("Account, 40 px") { AccountSpool(.account(.sampleBlue, initial: "N")) }
            caption("Selected: 50 px ring + pill") { AccountSpool(.account(.sampleBlue, initial: "N"), isActive: true) }
            caption("Add account") { AccountSpool(.add) }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(GNToken.bgRail.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }

    private func caption<Content: View>(_ text: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            content()
            Text(text).font(GNFont.hint).foregroundStyle(GNToken.text2.color).multilineTextAlignment(.center).frame(width: 100)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ControlSamples: View {
    @State private var off = false
    @State private var on = true
    @State private var account = true
    @State private var choice = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            line("Toggle") {
                Toggle("", isOn: $off).toggleStyle(GNSwitchStyle()).labelsHidden()
                Toggle("", isOn: $on).toggleStyle(GNSwitchStyle()).labelsHidden()
                Toggle("", isOn: $account).toggleStyle(GNSwitchStyle(tint: .sampleBlue)).labelsHidden()
            }
            line("Select") {
                GNPopup(selection: $choice, options: [.init("Row Below", value: 1), .init("Row Above", value: 2)])
            }
            line("Buttons") {
                Button("Preview") {}.buttonStyle(GNSecondaryButtonStyle())
                Button("Compose") {}.buttonStyle(GNPrimaryButtonStyle())
                GNSendButton(tint: .sampleBlue) {}
            }
            line("Field") {
                Text("Out until Jan 4")
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                    .padding(.horizontal, 12)
                    .frame(width: 180, height: 34, alignment: .leading)
                    .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
            }
            line("Chips") {
                GNChip("Nodo", dot: .sampleBlue)
                GNChip("Inbox")
                GNKeyChip("E")
            }
            line("Icons") {
                GNIconButton("archivebox", label: "Archive") {}
                GNIconButton("trash", label: "Trash", isActive: true) {}
                GNSendButton(tint: .sampleBlue, title: "Send") {}
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }

    private func line<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(label).font(GNFont.control).foregroundStyle(GNToken.text2.color).frame(width: 60, alignment: .leading)
            content()
        }
    }
}

struct TypeSamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Conversation subject 22 / 600").font(GNFont.subject)
            Text("Pane and column titles 15 / 600").font(GNFont.title)
            Text("Sender 13.5 / 700 unread, 500 read").font(GNFont.senderUnread)
            Text("Message body 14, line height 1.5").font(GNFont.body)
            Text("Labels and controls 13 / 500").font(GNFont.control)
            Text("Hints and captions 12").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            HStack(spacing: 14) {
                Text("09:12")
                Text("1 of 96")
                Text("212 KB")
                Text("SF Mono 11")
            }
            .font(GNFont.mono)
            .foregroundStyle(GNToken.text2.color)
        }
        .foregroundStyle(GNToken.text.color)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

struct LineSample: View {
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                VStack(spacing: 0) {
                    ConversationLine(tint: .sampleBlue).frame(height: 83)
                    ConversationLine(tint: .sampleBlue, style: .dashed).frame(height: 83)
                }
                VStack(spacing: 26) {
                    ForEach(0..<3, id: \.self) { _ in
                        SenderAvatar(.read, tint: .sampleBlue, initials: "LD")
                            .scaleEffect(32 / SenderAvatar.size)
                            .frame(width: 32, height: 32)
                            .conversationLineCutout()
                    }
                }
            }
            .frame(width: 44, height: 166)
            Text(
                "2 px line in the account colour through the 32 px avatars (3 px gap ring in bg-surface). "
                    + "Dashed from the last message to the reply box; solid once you are replying."
            )
                .font(GNFont.hint)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(GNToken.text2.color)
        }
    }
}
