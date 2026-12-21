import GNCore
import GNDesign
import SwiftUI

/// The first-run window, 680×460: the steps on the left, the current one on the right.
struct OnboardingView: View {
    let model: OnboardingModel

    var body: some View {
        HStack(spacing: 0) {
            StepList(model: model)
                .frame(width: 210)
                .frame(maxHeight: .infinity)
                .background(GNToken.bgRail.color)
            Rectangle().fill(GNToken.border.color).frame(width: 1)
            StepContent(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(GNToken.bgSurface.color)
        }
        .frame(width: 680, height: 460)
        .animation(.easeOut(duration: 0.18), value: model.step)
        .animation(.easeOut(duration: 0.18), value: model.isWaiting)
    }
}

/// Filled circle for a finished step, ring for the current one, hollow for the next ones, on a line in the account colour.
private struct StepList: View {
    let model: OnboardingModel

    private var tint: Color { model.account?.tint.color ?? GNToken.accP.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(OnboardingStep.allCases, id: \.self) { step in
                row(step)
            }
            Spacer()
        }
        .padding(.leading, 24)
        .padding(.top, 72)
        .accessibilityElement(children: .contain)
    }

    private func row(_ step: OnboardingStep) -> some View {
        let progress = model.progress(of: step)
        return HStack(spacing: 14) {
            ZStack {
                Circle().strokeBorder(progress == .done ? .clear : (progress == .current ? GNToken.text.color : GNToken.text3.color), lineWidth: 2)
                    .background(Circle().fill(progress == .done ? tint : .clear))
                    .frame(width: 18, height: 18)
                if progress == .done {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(GNToken.onAcc.color)
                }
            }
            .frame(width: 18)
            Text(step.title)
                .font(.system(size: 13, weight: progress == .current ? .semibold : .regular))
                .foregroundStyle(progress == .current ? GNToken.text.color : (progress == .done ? GNToken.text2.color : GNToken.text3.color))
        }
        .frame(height: 22)
        .padding(.bottom, 18)
        .background(alignment: .topLeading) {
            if step != .ready {
                Rectangle().fill(progress == .done ? tint : GNToken.border.color).frame(width: 2, height: 40).offset(x: 8, y: 20)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.title), \(progress == .done ? "done" : progress == .current ? "current step" : "next")")
    }
}

private struct StepContent: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            art.frame(height: 100, alignment: .topLeading).padding(.bottom, 24)
            Text(title).font(.system(size: 28, weight: .semibold)).foregroundStyle(GNToken.text.color).padding(.bottom, 12)
            Text(text).font(.system(size: 14.5)).foregroundStyle(GNToken.text2.color)
                .lineSpacing(5).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380, alignment: .leading)
            if let chip { AccountChip(account: chip).padding(.top, 16) }
            if let problem = model.problem {
                Text(problem).font(GNFont.control).foregroundStyle(GNToken.danger.color).padding(.top, 12)
            }
            HStack(spacing: 10) { buttons }.padding(.top, 28)
            Spacer(minLength: 0)
        }
        .padding(.leading, 44)
        .padding(.top, 52)
        .padding(.trailing, 32)
    }

    private var chip: OnboardingAccount? {
        [.notifications, .defaultMail, .ready].contains(model.step) ? model.account : nil
    }

    private var title: String {
        switch model.step {
        case .welcome: "Welcome to gnative"
        case .account: model.isWaiting ? "Waiting for browser…" : "Add Your Google Account"
        case .notifications: "Stay in the Loop"
        case .defaultMail: "Make gnative Your Mail App"
        case .ready: "You’re All Set"
        }
    }

    private var text: String {
        switch model.step {
        case .welcome: "A fast, native Gmail client for your Mac."
        case .account:
            model.isWaiting
                ? "Finish signing in with Google in your browser. If it opened in the wrong browser profile, "
                + "choose Copy Link and paste it where you’re signed in."
                : "gnative opens your browser so you can sign in with Google. Your password never goes through the app."
        case .notifications:
            "Get a notification when new mail arrives, with quick actions to archive, mark as read or trash. You can change this anytime in Settings."
        case .defaultMail: "Open email links from your browser and other apps in gnative. You can change this anytime in Settings, under General."
        case .ready: "Your mail is syncing. Your messages will show up in the window in a moment."
        }
    }

    @ViewBuilder
    private var art: some View {
        switch model.step {
        case .welcome:
            AccountSpool(.all(AccountPalette.entries.prefix(4).map(\.tint))).scaleEffect(2.2).frame(width: 88, height: 88)
        case .account:
            DashedSpool(waiting: model.isWaiting)
        case .notifications: badged("bell")
        case .defaultMail: badged("link")
        case .ready: badged("checkmark", tint: GNToken.ok.color)
        }
    }

    private func badged(_ symbol: String, tint: Color? = nil) -> some View {
        let account = model.account
        return ZStack(alignment: .bottomTrailing) {
            AccountSpool(.account(account?.tint ?? AccountPalette.entries[0].tint, initial: account?.initial ?? ""))
                .scaleEffect(2.2).frame(width: 88, height: 88)
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(tint ?? GNToken.text.color)
                .frame(width: 34, height: 34).background(GNToken.bgRaised.color, in: Circle())
                .overlay(Circle().strokeBorder(GNToken.bgSurface.color, lineWidth: 3)).offset(x: 14, y: 4)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.step {
        case .welcome:
            primary("Continue") { model.start() }
        case .account where model.isWaiting:
            secondary("Cancel") { model.cancelSignIn() }
            secondary("Copy Link") { model.copyLink() }
            primary("Open Again") { model.openAgain() }
        case .account:
            secondary("Not Now") { model.skip() }
            primary("Add Account") { model.addAccount() }
        case .notifications:
            secondary("Not Now") { model.skip() }
            primary("Allow Notifications") { model.allowNotifications() }
        case .defaultMail:
            secondary("Not Now") { model.skip() }
            primary("Make Default") { model.makeDefault() }
        case .ready:
            primary("Open Mailbox") { model.openMailbox() }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(GNPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(GNSecondaryButtonStyle())
    }
}

/// The dashed spool: a "+" before the sign-in, a globe with an arc while the browser is open.
private struct DashedSpool: View {
    let waiting: Bool
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().strokeBorder(GNToken.text3.color, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
            if waiting {
                Circle().trim(from: 0, to: 0.27).stroke(GNToken.text.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(turning ? 360 : 0))
                    .animation(.linear(duration: 1.4).repeatForever(autoreverses: false), value: turning)
                Image(systemName: "globe").font(.system(size: 26)).foregroundStyle(GNToken.text2.color)
            } else {
                Image(systemName: "plus").font(.system(size: 28, weight: .light)).foregroundStyle(GNToken.text2.color)
            }
        }
        .frame(width: 88, height: 88)
        .onAppear { turning = true }
        .accessibilityHidden(true)
    }
}

private struct AccountChip: View {
    let account: OnboardingAccount

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(account.tint.color).frame(width: 9, height: 9)
            Text(account.email).font(.system(size: 14)).foregroundStyle(GNToken.text2.color)
        }
        .padding(.horizontal, 16)
        .frame(height: 34)
        .overlay(Capsule().strokeBorder(GNToken.border.color, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
    }
}
