import AppKit
import Foundation
import GNCore

/// Receives `mailto:` links (a click in the browser, "Make gnative Default") and hands the parsed draft to the app. A link that arrives
/// before the app is ready waits for it.
@MainActor
final class MailtoHandler: NSObject {
    static let shared = MailtoHandler()

    private var onDraft: (@MainActor (MailtoDraft) -> Void)?
    private var waiting: [MailtoDraft] = []
    private var installed = false

    func install(onDraft: @escaping @MainActor (MailtoDraft) -> Void) {
        self.onDraft = onDraft
        for draft in waiting { onDraft(draft) }
        waiting = []
        guard !installed else { return }
        installed = true
        // SwiftUI installs its own URL handler while the app finishes launching; ours goes in after it, so `mailto:` is ours.
        if NSApp?.isRunning == true {
            register()
        } else {
            NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MailtoHandler.shared.register() }
            }
        }
    }

    private func register() {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handle(_:reply:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handle(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue, let url = URL(string: text),
              let draft = MailtoParser.parse(url) else { return }
        MainActor.assumeIsolated { deliver(draft) }
    }

    func deliver(_ draft: MailtoDraft) {
        guard let onDraft else {
            waiting.append(draft)
            return
        }
        onDraft(draft)
    }
}
