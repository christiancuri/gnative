import Foundation
@testable import GNAppCore
import GNCore
import Testing

@Suite struct BackgroundSettingTests {
    @Test func backgroundDownloadsAreOnByDefaultAndFollowTheSavedSetting() {
        let suite = "gnative-bg-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let domain = DomainPreferences(defaults: defaults)
        #expect(domain.downloadInBackground)

        let storage = PreferencesStorage(defaults: defaults)
        var prefs = storage.loadApp()
        prefs.advanced.downloadInBackground = false
        _ = storage.saveApp(prefs, replacing: nil)
        #expect(!domain.downloadInBackground)
    }

    @Test func thePushTopicComesFromTheBundleValueAndEmptyMeansOff() {
        #expect(AppServicesConfiguration.pushTopic(from: " projects/example/topics/gmail-push\n") == "projects/example/topics/gmail-push")
        #expect(AppServicesConfiguration.pushTopic(from: "") == nil)
        #expect(AppServicesConfiguration.pushTopic(from: "   ") == nil)
        #expect(AppServicesConfiguration.pushTopic(from: nil) == nil)
        #expect(AppServicesConfiguration.pushTopic(from: 3) == nil)
    }

    @Test func powerConditionsAnswerWithoutCrashing() {
        // Whatever this machine is doing, the check returns (it reads Low Power Mode and the battery).
        _ = PowerConditions.allowsBackgroundWork()
    }
}
