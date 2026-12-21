import Foundation
import GNCore
import Observation
import Sparkle

/// Sparkle updates. The feed and the EdDSA public key come from Info.plist (see project.yml).
///
/// The updater only starts when `SUFeedURL` / `SUPublicEDKey` are real values, so a
/// misconfigured build disables "Check for Updates…" instead of failing at runtime.
@MainActor
@Observable
final class Updater {
    @ObservationIgnored private let controller: SPUStandardUpdaterController?

    /// When Sparkle last looked for an update; refreshed after each check and when Settings shows it.
    private(set) var lastChecked: Date?
    let version: String
    let build: String?

    init(bundle: Bundle = .main) {
        version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        controller = Self.isConfigured(bundle: bundle)
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
        refresh()
    }

    /// Reads Sparkle's own record of the last check (it also counts the automatic ones).
    func refresh() { lastChecked = controller?.updater.lastUpdateCheckDate }

    func statusText(now: Date = Date()) -> String {
        UpdateStatusText.make(version: version, build: build, lastChecked: lastChecked, now: now)
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
        refresh()
        // The check runs on; look again once Sparkle has recorded it.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.refresh()
        }
    }

    static func isConfigured(bundle: Bundle) -> Bool {
        guard let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), url.scheme == "https",
              let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              !key.isEmpty
        else { return false }
        return true
    }
}
