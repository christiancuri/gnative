import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// "Code Requested": the sign-in code of the newest message that has one, above the first message. Digits sit in separate boxes;
/// Copy Code (⇧⌘C) copies, marks the thread read, and says "Copied" for two seconds. A magic link gets "Open Sign-in Link" instead.
struct LoginCodeBannerView: View {
    let banner: LoginCodeBanner
    let now: Date
    let tint: AccountTint
    let key: ThreadKey?
    let perform: (ConversationIntent) -> Void
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Code Requested").font(GNFont.title).foregroundStyle(GNToken.text.color)
                    Text(banner.caption(now: now)).font(GNFont.control).foregroundStyle(GNToken.text3.color)
                }
                if case let .code(code) = banner.kind { CodeBoxes(code: code, tint: tint) }
                if banner.isLikelyExpired(now: now) {
                    Label("May have expired", systemImage: "clock").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                }
            }
            Spacer(minLength: 8)
            action
        }
        .padding(16)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(tint.color.opacity(0.45)))
        .accessibilityElement(children: .contain)
        .onDisappear { resetTask?.cancel() }
    }

    @ViewBuilder
    private var action: some View {
        switch banner.kind {
        case let .code(code):
            Button { copy(code) } label: {
                HStack(spacing: 6) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 12, weight: .semibold))
                    Text(copied ? "Copied" : "Copy Code")
                }
                .frame(minWidth: 96)
            }
            .buttonStyle(GNPrimaryButtonStyle())
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .accessibilityLabel(copied ? "Copied" : "Copy code")
            .accessibilityHint(LoginCodeBanner.accessibilityLabel(code: code))
        case let .link(url):
            Button("Open Sign-in Link") {
                if let key { perform(.openSignInLink(key, url)) }
            }
            .buttonStyle(GNPrimaryButtonStyle())
        }
    }

    private func copy(_ code: String) {
        perform(.copyCode(code))
        copied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}

/// The characters of a code, one rounded box each, in the groups of `LoginCodeBanner.groups(of:)`.
private struct CodeBoxes: View {
    let code: String
    let tint: AccountTint

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(LoginCodeBanner.groups(of: code).enumerated()), id: \.offset) { _, group in
                HStack(spacing: 6) {
                    ForEach(Array(group.enumerated()), id: \.offset) { _, character in
                        Text(String(character))
                            .font(.system(size: 22, weight: .semibold, design: .monospaced))
                            .foregroundStyle(GNToken.text.color)
                            .frame(width: 32, height: 42)
                            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous).strokeBorder(GNToken.border.color))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LoginCodeBanner.accessibilityLabel(code: code))
    }
}
