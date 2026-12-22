#if DEBUG
import AppKit
import GNCore
import GNDesign
import GNStore
import SwiftUI

/// Debug-only: with `GN_SETTINGS_CAPTURE_DIR` set, the app renders every Settings panel (dark and light) as PNG into that directory with
/// fictional data and quits. Used for docs/evidence/SW-50.
@MainActor
enum SettingsCapture {
    private struct Scenario {
        let name: String
        let apply: @MainActor (SettingsModel) -> Void
        var customColour = false
        var removeAlert = false
    }

    private static var scenarios: [Scenario] {
        let panes = AppPane.allCases.enumerated().map { index, pane in
            Scenario(name: String(format: "%02d-%@", 10 + index, pane.rawValue)) { $0.appPane = pane }
        }
        return panes + [
            Scenario(name: "19-account-nodo") { $0.scope = .account(FixtureDataSource.nodo) },
            Scenario(name: "21-filters-nodo") {
                $0.scope = .account(FixtureDataSource.nodo)
                $0.accountPage = .filters
            },
            Scenario(name: "64-remove-account-alert", apply: { $0.scope = .account(FixtureDataSource.nodo) }, removeAlert: true),
            Scenario(name: "63-account-colour", apply: { $0.scope = .account(FixtureDataSource.nodo) }, customColour: true),
        ]
    }

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_SETTINGS_CAPTURE_DIR"] else { return }
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for scenario in scenarios {
                for dark in [true, false] { await capture(scenario, dark: dark, directory: directory) }
            }
            NSApp.terminate(nil)
        }
    }

    private static func makeModel() async -> SettingsModel {
        let main = MainWindowModel.fixture()
        await main.loadAll()
        let suite = "gn.capture.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let preferences = PreferencesStore(defaults: defaults)
        preferences.app.general.deleteKey = .promptForPreference
        preferences.app.shortcuts.set = .gmail
        preferences.app.general.showLoginCodeHUD = true
        preferences.setAccount(FixtureDataSource.atelier) { $0.notify = .none }
        let store = try? MailStore.inMemory()
        let library = store.map(StoreLibrary.init(store:))
        if let library { await seed(library, preferences) }
        let sentry = filter("sentry.io", words: "TokenExpiredError", skipInbox: true, label: "Incidents")
        let invoice = filter(nil, subject: "invoice", markRead: true, label: "Invoices")
        let admin = FixtureAccountAdmin(filters: [FixtureDataSource.nodo: [FilterItem(id: "f1", draft: sentry), FilterItem(id: "f2", draft: invoice)]])
        let services = SettingsServices(library: library ?? SeededLibrary(), accounts: admin, ai: FixtureAISettings())
        let model = SettingsModel(preferences: preferences, colors: main.colors, services: services) { main.accounts }
        model.filterCounts[FixtureDataSource.nodo] = 2
        return model
    }

    private static func filter(
        _ from: String?,
        words: String = "",
        subject: String = "",
        skipInbox: Bool = false,
        markRead: Bool = false,
        label: String
    ) -> FilterDraft {
        var draft = FilterDraft()
        draft.from = from ?? ""
        draft.hasWords = words
        draft.subject = subject
        draft.skipInbox = skipInbox
        draft.markRead = markRead
        draft.applyLabel = true
        draft.labelID = "label-\(label.lowercased())"
        draft.labelName = label
        return draft
    }

    private static func seed(_ library: StoreLibrary, _ preferences: PreferencesStore) async {
        let signatures = [
            Signature(id: "s-personal", name: "Personal", bodyHTML: RichTextLite.html(fromPlain: "Lia"), position: 0),
            Signature(id: "s-nodo", name: "Nodo", bodyHTML: RichTextLite.html(fromPlain: "Lia Duarte · Backend, Nodo"), position: 1),
            Signature(id: "s-atelier", name: "Atelier", bodyHTML: RichTextLite.html(fromPlain: "Lia Duarte · Atelier Duarte, brand and web design"),
                position: 2),
        ]
        for signature in signatures { await library.save(signature) }
        let templates = [
            ("Meeting follow-up", "Thanks for the time today. Here is what we agreed and who owns it."),
            ("Invoice sent", "Invoice attached, due in 15 days. Pix key is in the PDF."),
            ("Out this week", "I’m out until Monday and will reply then."),
        ]
        for (index, item) in templates.enumerated() {
            await library.save(Template(id: "t\(index)", name: item.0, bodyHTML: RichTextLite.html(fromPlain: item.1), position: index))
        }
        preferences.setAccount(FixtureDataSource.personal) { $0.newMessageSignatureID = "s-personal" }
        preferences.setAccount(FixtureDataSource.nodo) {
            $0.newMessageSignatureID = "s-nodo"
            $0.replySignatureID = "s-nodo"
        }
        preferences.setAccount(FixtureDataSource.atelier) { $0.newMessageSignatureID = "s-atelier" }
    }

    private static func capture(_ scenario: Scenario, dark: Bool, directory: String) async {
        SettingsCaptureFlags.customColourOpen = scenario.customColour
        let model = await makeModel()
        scenario.apply(model)
        let size = NSSize(width: 1160, height: 800)
        let content = SettingsView(model: model).frame(width: size.width, height: size.height)
        let hosting: NSHostingView<AnyView>
        if scenario.removeAlert, let account = model.selectedAccount {
            // The sheet itself needs a live window: draw the alert over a dimmed Settings, as the sheet does.
            let alert = RemoveAccountAlert(account: account, tint: model.tint(for: account.id), confirm: { _ in }, cancel: {})
                .clipShape(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
            hosting = NSHostingView(rootView: AnyView(content.overlay { Color.black.opacity(0.35).overlay { alert } }))
        } else {
            hosting = NSHostingView(rootView: AnyView(content))
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(1500))
        guard let frameView = window.contentView?.superview, let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(scenario.name)-\(dark ? "dark" : "light").png"))
        }
        window.close()
    }
}

/// A fixed library for the capture when no database can be opened.
@MainActor
private final class SeededLibrary: SettingsLibrary {
    func signatures() async -> [Signature] { [] }
    func save(_ signature: Signature) async {}
    func deleteSignature(id: String) async {}
    func templates() async -> [Template] { [] }
    func save(_ template: Template) async {}
    func deleteTemplate(id: String) async {}
}
#endif
