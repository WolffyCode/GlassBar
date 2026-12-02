import AppKit
import ApplicationServices
import Combine
import GlassBarCore
import ServiceManagement

/// Live facts the settings window shows. Filled in by the coordinator.
@MainActor
final class StatusModel: ObservableObject {
    static let unplacedReason = "尚未确认位置"

    @Published var selectedDisplayID = CGMainDisplayID()
    @Published var inventory = Inventory(items: [], timestamp: .distantPast)
    @Published var layout = MenuBarLayout.resolve(Inventory(items: []), toggle: nil, separator: nil)
    let systemVersion: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion)"
    }()
    /// As in "0.1.0 (1)": the release version and the build it came from.
    let appVersion: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "未知版本"
        guard let build = info["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }()
    var isEngineSupported: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 }
    var engineName: String { isEngineSupported ? "分隔符引擎" : "尚无可用引擎" }
    @Published var itemStates: [ItemKey: ItemManagementState] = [:]
    /// Both groups in menu bar order, left to right, as they will be once the moves under way and waiting are made;
    /// a move that fails drops out, putting its item back. Items whose group is unknown are in neither.
    @Published var itemOrder = ItemOrder(hidden: [], visible: [])
    /// The moves under way or waiting; nil when there are none.
    @Published var moveProgress: MoveProgress?
    @Published var lastPressFailure: PanelPressFailure?
    @Published var runtimeState: RuntimeState = .loadingInventory
    @Published var isTrusted = false
    @Published var loginItemEnabled = false

    /// Whether enabling the login item failed the last time it was tried.
    @Published var loginItemError: String?

    /// An item nothing has been said about yet cannot be moved.
    func itemState(of key: ItemKey) -> ItemManagementState {
        itemStates[key] ?? ItemManagementState(isCollapsed: nil, activity: .unavailable(Self.unplacedReason))
    }

    func refreshPermissions() {
        isTrusted = AXIsProcessTrusted()
        loginItemEnabled = SMAppService.mainApp.status == .enabled
    }

    func setLoginItem(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            loginItemError = String(describing: error)
            Log.app.error("login item \(enabled ? "registration" : "removal") failed: \(error)")
        }
        refreshPermissions()
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    private static func open(_ scheme: String) {
        guard let url = URL(string: scheme) else { return }
        NSWorkspace.shared.open(url)
    }
}
