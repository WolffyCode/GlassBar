import AppKit
import GlassBarCore

// The entry point is `main.swift`; `@main` here would leave the delegate uninstantiated on this SDK.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: AppCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let start = Self.howStarted()
        let coordinator = AppCoordinator()
        coordinator.start()
        self.coordinator = coordinator
        // Ordered front while launching was still under way, the window never appeared; a reopen, made once
        // GlassBar runs, shows it. So the launch window waits for the next turn of the main run loop.
        DispatchQueue.main.async {
            coordinator.showLaunchWindow(for: start)
        }
    }

    /// Opening GlassBar again while it runs, from the Dock, Finder or Launchpad, brings up its settings: it has no
    /// other window to show.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Log.app.notice("reopened while running; opening settings")
        coordinator?.openSettings()
        return false
    }

    private static func howStarted() -> LaunchWindow.Start {
        if AppUpdater.consumeRelaunchMark() {
            Log.app.notice("relaunched by the updater")
            return .afterUpdate
        }
        return isLaunchedAsLoginItem() ? .asLoginItem : .byUser
    }

    /// macOS marks the launch event of a login item; it is the event being handled while launching finishes.
    private static func isLaunchedAsLoginItem() -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isOpenApplication = event?.eventID == AEEventID(kAEOpenApplication)
        let launchProperty = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))
        let isLoginItem = isOpenApplication && launchProperty?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        Log.app.notice("launch event: \(event.map { fourCharacters($0.eventClass) + "/" + fourCharacters($0.eventID) } ?? "none"), "
                       + "launch property: \(launchProperty.map { fourCharacters($0.enumCodeValue) } ?? "none") -> login item=\(isLoginItem)")
        return isLoginItem
    }

    private static func fourCharacters(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
