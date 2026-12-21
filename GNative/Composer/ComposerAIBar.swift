import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// "Draft with AI": the bar inside the composer. Describe the message, watch it being written (Stop), then describe a change or
/// use a quick action (Polish, the ⋯ menu), step through the AI's changes and rate the result. The border and glow use the sender
/// account colour. With no provider it explains and offers "Set up AI…".
struct ComposerAIBar: View {
    @Bindable var model: ComposerModel
    @Bindable var session: ComposerSession
    let tint: AccountTint
    @FocusState private var focused: Bool
    @Environment(\.openWindow) private var openWindow

    private var canSubmit: Bool {
        let hasText = !model.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText || model.mode.isReply || session.aiStage == .refine
    }

    private var isRefining: Bool { session.aiStage == .refine && session.aiError == nil }

    var body: some View {
        Group {
            if isRefining {
                // One row when the pane is wide enough for the field and every control; otherwise the controls go below.
                ViewThatFits(in: .horizontal) {
                    row(controlsInline: true)
                    row(controlsInline: false)
                }
            } else {
                row(controlsInline: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(tint.color, lineWidth: 1.5))
        .shadow(color: tint.color.opacity(session.aiStage == .writing ? 0.4 : 0.28), radius: 10)
        .onAppear { focused = true }
        .onChange(of: session.aiStage) { _, stage in if stage != .writing { focused = true } }
        .onExitCommand { session.closeAIBar() }
        .popover(isPresented: $session.aiNotConfigured, arrowEdge: .top) {
            AISetupPopover(
                tint: tint,
                notNow: { session.aiNotConfigured = false },
                setUp: {
                    session.aiNotConfigured = false
                    openAISettings(openWindow)
                }
            )
        }
    }

    private func row(controlsInline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AISparkle(tint: tint, isWorking: session.aiStage == .writing)
                if session.aiStage == .writing {
                    writing
                } else if let message = session.aiError {
                    failure(message)
                } else {
                    field.frame(minWidth: controlsInline && isRefining ? 150 : 0)
                    if isRefining && controlsInline { refineControls }
                }
                Button { session.closeAIBar() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(GNToken.text3.color)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .help("Close (Esc)")
            }
            if isRefining && !controlsInline { refineControls.padding(.leading, 28) }
        }
    }

    // MARK: States

    private var field: some View {
        HStack(spacing: 8) {
            TextField(session.aiStage == .refine ? "Describe your change" : "Describe your message", text: $model.aiPrompt)
                .textFieldStyle(.plain)
                .font(GNFont.body)
                .foregroundStyle(GNToken.text.color)
                .focused($focused)
                .onSubmit { if canSubmit { session.submitAI() } }
                .accessibilityLabel(session.aiStage == .refine ? "Describe your change" : "Describe your message")
            if session.aiStage == .idle, model.mode.isReply, model.aiPrompt.isEmpty {
                Text("↵ writes a reply").font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1).fixedSize()
            }
            // While refining, the arrow shows once there is a change to send (Polish and ⋯ cover the empty case).
            if session.aiStage != .refine || !model.aiPrompt.isEmpty {
                Button { session.submitAI() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                        .frame(width: 26, height: 26).background(tint.color, in: Circle())
                }
                .buttonStyle(.plain)
                .opacity(canSubmit ? 1 : 0.4)
                .disabled(!canSubmit)
                .accessibilityLabel("Write")
            }
        }
    }

    private var writing: some View {
        HStack(spacing: 10) {
            AIShimmerText(text: "Writing…")
            Spacer(minLength: 8)
            Button { session.stopAI() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill").font(.system(size: 9))
                    Text("Stop").font(GNFont.control)
                }
                .foregroundStyle(GNToken.onAcc.color)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(tint.color, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop")
        }
    }

    private func failure(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(GNToken.danger.color)
            Text(message).font(GNFont.control).foregroundStyle(GNToken.danger.color).lineLimit(1)
            Button("Retry") { session.retryAI() }.buttonStyle(GNPillButtonStyle(tint: tint))
            Spacer(minLength: 8)
        }
    }

    /// Polish, the ⋯ menu, undo and redo of the AI's changes, thumbs.
    private var refineControls: some View {
        HStack(spacing: 6) {
            Button("Polish") { session.apply(.polish) }.buttonStyle(GNPillButtonStyle())
            Menu {
                ForEach(AIRefineAction.menu, id: \.self) { action in
                    Button(action.title) { session.apply(action) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(GNToken.text2.color)
                    .frame(width: 26, height: 26).background(GNToken.bgHover.color, in: Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More changes")
            Divider().frame(height: 16)
            smallIcon("arrow.uturn.backward", label: "Undo AI change", enabled: session.aiCanUndo) { session.undoAI() }
            smallIcon("arrow.uturn.forward", label: "Redo AI change", enabled: session.aiCanRedo) { session.redoAI() }
            smallIcon(session.aiFeedback == .up ? "hand.thumbsup.fill" : "hand.thumbsup", label: "Good result", enabled: true) { session.rate(.up) }
            smallIcon(session.aiFeedback == .down ? "hand.thumbsdown.fill" : "hand.thumbsdown", label: "Bad result", enabled: true) { session.rate(.down) }
        }
    }

    private func smallIcon(_ name: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12)).foregroundStyle(GNToken.text2.color).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .help(label)
    }

}

/// What "Draft with AI" shows while no provider is set up.
struct AISetupPopover: View {
    let tint: AccountTint
    let notNow: () -> Void
    let setUp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Draft with AI isn’t set up").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text("Pick a provider in Settings (Claude, OpenAI or an agent on this Mac). Nothing leaves your Mac until you ask for a draft.")
                .font(GNFont.hint)
                .foregroundStyle(GNToken.text2.color)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Not now", action: notNow).buttonStyle(GNPillButtonStyle())
                Button("Set up AI…", action: setUp).buttonStyle(GNPillButtonStyle(tint: tint))
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

/// The sparkle of the bar; while the AI writes it cycles through its colours.
private struct AISparkle: View {
    let tint: AccountTint
    let isWorking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 14))
            .foregroundStyle(tint.color)
            .symbolEffect(.variableColor.iterative, isActive: isWorking && !reduceMotion)
            .frame(width: 18)
            .accessibilityHidden(true)
    }
}

/// "Writing…" with a light sweeping across it.
private struct AIShimmerText: View {
    let text: String
    @State private var phase: CGFloat = -0.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .font(GNFont.control)
            .foregroundStyle(GNToken.text3.color)
            .overlay {
                if !reduceMotion {
                    Text(text)
                        .font(GNFont.control)
                        .foregroundStyle(GNToken.text.color)
                        .mask {
                            GeometryReader { proxy in
                                LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: proxy.size.width * 0.6)
                                    .offset(x: proxy.size.width * phase)
                            }
                        }
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1.0 }
            }
            .accessibilityLabel(text)
    }
}
