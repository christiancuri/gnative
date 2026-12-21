import GNDesign
import SwiftUI

/// "Waiting for Google in your browser…" with Cancel and Open the page again (SW-72). Shown wherever Add Account lives: the No
/// Accounts screen and, over the main window, whenever a sign-in from the rail, the menu or Settings is pending.
struct SignInWaitingCard: View {
    let cancel: () -> Void
    let openAgain: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("Waiting for Google in your browser…").font(GNFont.control).foregroundStyle(GNToken.text.color)
            Spacer(minLength: 8)
            Button("Open the page again", action: openAgain).buttonStyle(GNSecondaryButtonStyle())
            Button("Cancel", action: cancel).buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .frame(maxWidth: 520)
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).strokeBorder(GNToken.border.color))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }
}

#if DEBUG
#Preview("Waiting · dark") { SignInWaitingCard(cancel: {}, openAgain: {}).padding(24).preferredColorScheme(.dark) }
#Preview("Waiting · light") { SignInWaitingCard(cancel: {}, openAgain: {}).padding(24).preferredColorScheme(.light) }
#endif
