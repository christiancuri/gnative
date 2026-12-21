import AppKit
import GNAppCore
import GNCore
import GNDesign
import SwiftUI

/// The live effects of the onboarding: the real sign-in, notification permission and default mail app.
@MainActor
final class LiveOnboardingEffects: OnboardingEffects {
    private let main: MainWindowModel

    init(main: MainWindowModel) { self.main = main }

    func addAccount() async throws -> OnboardingAccount {
        guard let services = main.services else { throw OnboardingError.servicesNotReady }
        let account = try await services.addAccount()
        let tint = main.colors.ensureTint(for: account.id.rawValue)
        return OnboardingAccount(email: account.email, initial: String(account.email.prefix(1)).uppercased(), tint: tint)
    }

    /// Stops the loopback server and the pending sign-in; the button works again at once.
    func cancelSignIn() {
        SignInLinks.shared.clear()
        if let services = main.services { Task { await services.cancelSignIn() } }
    }

    func copySignInLink() {
        guard let url = SignInLinks.shared.last else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    func openSignInLink() {
        guard let url = SignInLinks.shared.last else { return }
        NSWorkspace.shared.open(url)
    }

    func requestNotifications() async -> Bool { await SystemNotificationCenter().prepare() }

    func makeDefaultMailApp() async -> Bool {
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "mailto")
        } catch {
            return false
        }
        return DefaultMailReader.current().isGNative
    }
}

enum OnboardingError: Error { case servicesNotReady }

/// Opens the onboarding window (680×460, no title bar) and closes it when the flow ends.
@MainActor
final class OnboardingController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var model: OnboardingModel?

    var isShowing: Bool { window != nil }

    func show(effects: any OnboardingEffects, onFinish: @escaping (_ addedAccount: Bool) -> Void) {
        guard window == nil else { window?.makeKeyAndOrderFront(nil); return }
        let model = OnboardingModel(effects: effects)
        model.onFinish = { [weak self] added in
            self?.close()
            onFinish(added)
        }
        let window = Self.makeWindow(content: OnboardingView(model: model))
        window.delegate = self
        self.model = model
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func close() {
        let closing = window
        window = nil
        model = nil
        closing?.delegate = nil
        closing?.close()
    }

    func windowWillClose(_ notification: Notification) {
        let model = model
        window = nil
        self.model = nil
        model?.windowClosed()
    }

    static func makeWindow(content: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 460), styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.identifier = NSUserInterfaceItemIdentifier("gn.onboarding")
        window.contentView = NSHostingView(rootView: content.ignoresSafeArea())
        return window
    }
}
