import Foundation
import Testing

@testable import Updates

struct UpdateSettingsTests {
    private let feed = "https://downloads.example.com/appcast.xml"
    private let key = "AbCdEf0123456789="

    @Test func aBuildWithBothValuesUpdatesItself() {
        #expect(UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: key]))
    }

    @Test func aBuildMissingEitherValueStartsNoUpdater() {
        #expect(!UpdateSettings.isConfigured(in: nil))
        #expect(!UpdateSettings.isConfigured(in: [:]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.publicKeyKey: key]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: "", UpdateSettings.publicKeyKey: key]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: " \n"]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: 3]))
    }

    @Test func betaVersionsAddTheBetaChannel() {
        #expect(UpdateSettings.allowedChannels(betaIsOn: true) == ["beta"])
        #expect(UpdateSettings.allowedChannels(betaIsOn: false).isEmpty)
    }

    @MainActor
    @Test func aBuildWithNoFeedOrKeyHasNoUpdater() {
        #expect(AppUpdater.standard(info: [:]) == nil)
        #expect(AppUpdater.standard(info: [UpdateSettings.feedKey: feed]) == nil)
    }

    @MainActor
    @Test func anUpdaterThatIsNotStartedReportsNoResultYet() {
        let defaults = UserDefaults(suiteName: "updates-tests-\(UUID().uuidString)")!
        let updater = AppUpdater(defaults: defaults, startingUpdater: false)
        #expect(updater.result == .unknown)
    }
}
