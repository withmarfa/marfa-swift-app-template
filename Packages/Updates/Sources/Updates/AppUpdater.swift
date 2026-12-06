import Foundation
import Observation
import Sparkle

/// The app's updater, which wraps Sparkle's standard controller.
///
/// It is made once at launch and only for a build that carries a feed and a public key. A build without them has no
/// updater, so the app shows no update controls.
@MainActor @Observable
public final class AppUpdater {
    /// What the last check found, for words in the app's own settings.
    public enum Result: Equatable, Sendable {
        case unknown
        case upToDate
        case available(version: String)
    }

    /// Whether a check may start now, which is not so while one runs.
    public private(set) var canCheckForUpdates = false
    /// What the last check in this run found.
    public private(set) var result = Result.unknown
    /// When the updater last asked the feed, if it has.
    public var lastCheckDate: Date? { controller.updater.lastUpdateCheckDate }
    /// Whether the updater looks by itself, once a day.
    public var checksAutomatically: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    private let controller: SPUStandardUpdaterController
    private let channels: Channels
    private var observation: NSKeyValueObservation?

    /// The updater for this build, or nil where the build carries no feed or key.
    public static func standard(
        info: [String: Any]? = Bundle.main.infoDictionary, defaults: UserDefaults = .standard
    ) -> AppUpdater? {
        UpdateSettings.isConfigured(in: info) ? AppUpdater(defaults: defaults) : nil
    }

    /// Starts the updater unless a test asks it not to.
    public init(defaults: UserDefaults, startingUpdater: Bool = true) {
        let channels = Channels(defaults: defaults)
        let controller = SPUStandardUpdaterController(
            startingUpdater: startingUpdater, updaterDelegate: channels, userDriverDelegate: nil)
        self.channels = channels
        self.controller = controller
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
        channels.owner = self
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) {
            [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
        }
    }

    /// Asks the feed now and shows the answer, whether there is a new version or not.
    public func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Answers which channels the updater may look in each time it checks, so a change to the beta choice applies to
    /// the next check without a restart.
    private final class Channels: NSObject, SPUUpdaterDelegate {
        private let defaults: UserDefaults
        weak var owner: AppUpdater?

        init(defaults: UserDefaults) {
            self.defaults = defaults
        }

        func allowedChannels(for updater: SPUUpdater) -> Set<String> {
            UpdateSettings.allowedChannels(betaIsOn: defaults.bool(forKey: UpdateSettings.betaKey))
        }

        func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
            let version = item.displayVersionString
            MainActor.assumeIsolated { owner?.result = .available(version: version) }
        }

        func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
            let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
            let onLatest = reason?.int32Value == SPUNoUpdateFoundReason.onLatestVersion.rawValue
            MainActor.assumeIsolated { owner?.result = onLatest ? .upToDate : .unknown }
        }
    }
}
