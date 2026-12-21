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

    init(bundle: Bundle = .main) {
        controller = Self.isConfigured(bundle: bundle)
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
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
