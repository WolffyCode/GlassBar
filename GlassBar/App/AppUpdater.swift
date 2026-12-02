import AppKit
import Combine
import GlassBarCore
import Sparkle

/// GlassBar's own updates, through Sparkle. The feed and the key that vouches for each download come from
/// `Configuration/Updates.xcconfig` by way of the Info.plist; a build without a key, such as one of a fork, never
/// checks. Sparkle checks once a day by a single timer and does nothing in between; the user can turn the daily
/// check off, and Sparkle keeps that choice itself.
@MainActor
final class AppUpdater: NSObject, ObservableObject {
    private static let relaunchMarkKey = "GlassBarUpdateRelaunchMark"
    private static let publicKeyInfoKey = "SUPublicEDKey"
    private static let feedInfoKey = "SUFeedURL"

    /// False when this build has no update key or feed, so there is nothing to check.
    let isConfigured: Bool
    @Published private(set) var canCheck = false
    @Published private(set) var automaticallyChecks = false

    private var controller: SPUStandardUpdaterController?
    private var canCheckObservation: NSKeyValueObservation?

    override init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let publicKey = (info[Self.publicKeyInfoKey] as? String) ?? ""
        let feed = (info[Self.feedInfoKey] as? String).flatMap(URL.init(string:))
        isConfigured = !publicKey.isEmpty && feed?.host?.isEmpty == false
        super.init()
    }

    func start() {
        guard isConfigured else {
            Log.app.notice("updates are not configured in this build; no update checks")
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        let updater = controller.updater
        automaticallyChecks = updater.automaticallyChecksForUpdates
        canCheck = updater.canCheckForUpdates
        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor in self?.canCheck = canCheck }
        }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    func setAutomaticallyChecks(_ isOn: Bool) {
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = isOn
        automaticallyChecks = updater.automaticallyChecksForUpdates
    }

    /// Whether this launch is the relaunch after an update. The mark is used up by reading it.
    static func consumeRelaunchMark() -> Bool {
        let defaults = UserDefaults.standard
        let mark = defaults.object(forKey: relaunchMarkKey) as? Date
        defaults.removeObject(forKey: relaunchMarkKey)
        return LaunchWindow.isUpdateRelaunch(markedAt: mark, now: Date())
    }
}

extension AppUpdater: SPUUpdaterDelegate {
    /// The relaunch that follows should open no window: the user asked for the update, not for settings.
    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        UserDefaults.standard.set(Date(), forKey: Self.relaunchMarkKey)
    }
}

extension AppUpdater: SPUStandardUserDriverDelegate {
    /// GlassBar has no Dock icon by default, so Sparkle is told that a scheduled update may be shown gently.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
