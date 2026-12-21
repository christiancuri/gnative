import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// AI Home (HANDOFF-2): sparkles, "Let’s write an email.", a large field with a gradient border from the account
/// colours, the account the AI picked and the hints. States: empty, writing, AI not set up.
struct AIHomeView: View {
    @Bindable var home: AIHomeModel
    let hub: ComposerHub
    @FocusState private var focused: Bool
    @Environment(\.openWindow) private var openWindow

    private var tints: [AccountTint] {
        if let id = hub.main.selection.scope.accountID { return [hub.main.tintFor(id)] }
        return hub.main.accounts.map { hub.main.tintFor($0.id) }
    }

    private var gradient: LinearGradient {
        let colors = tints.map(\.color)
        return LinearGradient(colors: colors.count > 1 ? colors : colors + colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                GNIconButton("xmark", label: "Close") { hub.closeAIHome() }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            Spacer(minLength: 0)
            VStack(spacing: 22) {
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(gradient)
                Text("Let’s write an email.").font(.system(size: 28, weight: .semibold)).foregroundStyle(GNToken.text.color)
                field.frame(maxWidth: 640)
                hints
            }
            .padding(.horizontal, 32)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GNToken.bgSurface.color)
        .onAppear { focused = true }
        .onChange(of: home.prompt) { hub.promptChanged() }
    }

    // MARK: Field

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if home.prompt.isEmpty {
                    Text(placeholder).font(.system(size: 17)).foregroundStyle(GNToken.text3.color).allowsHitTesting(false)
                }
                TextField("", text: $home.prompt, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .foregroundStyle(GNToken.text.color)
                    .lineLimit(2...8)
                    .focused($focused)
                    .disabled(home.phase == .writing || home.isNotConfigured)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) {
                            home.prompt += "\n"
                        } else {
                            hub.submitAIHome()
                        }
                        return .handled
                    }
                    .accessibilityLabel("Describe the email you want to write")
            }
            .frame(minHeight: 64, alignment: .topLeading)
            HStack(spacing: 10) {
                if home.isNotConfigured {
                    Text("AI isn’t set up yet. Choose a provider to start drafting.").font(GNFont.hint).foregroundStyle(GNToken.text2.color)
                } else if home.phase == .writing {
                    ProgressView().controlSize(.small)
                    Text("Writing…").font(GNFont.control).foregroundStyle(GNToken.text2.color)
                } else {
                    senderChip
                }
                Spacer(minLength: 8)
                trailingButton
            }
            .padding(.top, 14)
        }
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 14, trailing: 14))
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(gradient, lineWidth: 6).blur(radius: 14).opacity(0.45)
        )
        .overlay(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(gradient, lineWidth: 2))
    }

    private var placeholder: String {
        home.isNotConfigured ? "Describe the email you want to write…" : "Describe the email you want to write…"
    }

    @ViewBuilder
    private var trailingButton: some View {
        let tint = home.pick.map { hub.main.tintFor($0.sender.accountID) } ?? tints.first ?? AccountPalette.entries[0].tint
        if home.isNotConfigured {
            Button("Set up AI…") { openAISettings(openWindow) }.buttonStyle(GNPillButtonStyle(tint: tint))
        } else if home.phase == .writing {
            Button { hub.stopAIHome() } label: {
                Image(systemName: "stop.fill").font(.system(size: 12)).foregroundStyle(GNToken.onAcc.color)
                    .frame(width: GNSize.sendButton, height: GNSize.sendButton)
                    .background(tint.color, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop")
        } else {
            GNSendButton(tint: tint) { hub.submitAIHome() }
                .disabled(!home.canSubmit)
                .opacity(home.canSubmit ? 1 : 0.4)
        }
    }

    @ViewBuilder
    private var senderChip: some View {
        if let pick = home.pick {
            Menu {
                ForEach(hub.senders.filter { !$0.isAlias }) { sender in
                    Button(sender.accountName) { hub.chooseSender(sender) }
                }
            } label: {
                HStack(spacing: 8) {
                    Circle().fill(hub.main.tintFor(pick.sender.accountID).color).frame(width: 8, height: 8)
                    Text("From \(pick.sender.accountName)").foregroundStyle(GNToken.text.color)
                    if let name = pick.recipientName {
                        Text("· picked for \(name)").foregroundStyle(GNToken.text3.color)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(GNToken.text3.color)
                }
                .font(GNFont.control)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(GNToken.bgHover.color, in: Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Send from")
        }
    }

    private var hints: some View {
        HStack(spacing: 18) {
            if home.failed {
                Text("Couldn’t write the draft. Try again.").font(GNFont.hint).foregroundStyle(GNToken.danger.color)
            } else {
                hint("↵", "Send")
                hint("⇧↵", "New line")
            }
        }
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            GNKeyChip(key)
            Text(text).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
        }
    }
}
