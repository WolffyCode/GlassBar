import AppKit
import GlassBarCore

/// The right-click menu of an item that exposes no menu, for any app alike: the item is right-clicked where it is,
/// hidden or not, and whatever menu its app opens for that click is read through Accessibility and closed again at
/// once, off screen where the item is, so that the panel can show it under the icon. A chosen row is pressed by
/// opening the menu the same way once more. An app that opens nothing on a right click shows nothing, as on the
/// menu bar, and so does one whose menu Accessibility cannot read; its left-click behaviour never stands in.
///
/// Each opening holds the input gate, so that no move runs while the app's menu is open, and is refused while the
/// menu bar is not shown: a click while it is slid away could pull it down.
@MainActor
enum ItemContextMenu {
    /// Long enough for an app to answer the click; an app that opens no menu costs this much once per click.
    private static let openTimeout: TimeInterval = 1.0
    private static let openPoll: UInt64 = 15_000_000
    /// The menu's window can be listed slightly before Accessibility describes the menu.
    private static let describeTimeout: TimeInterval = 0.3
    private static let describePoll: UInt64 = 30_000_000
    private static let closeCheckDelay: UInt64 = 150_000_000

    enum Reading {
        case menu([MenuEntrySnapshot])
        /// The app opened no menu for the click.
        case nothingOpened
        /// The app opened a menu that Accessibility does not describe; it was closed again.
        case unreadable
        case failed(String)
    }

    private enum Opening {
        case opened(pid: pid_t, menuWindows: Set<CGWindowID>)
        case nothingOpened
        case refused(String)
    }

    /// Opens the app's right-click menu for the item and reads it. The menu is closed again before this returns.
    static func read(_ item: BarItem, controls: ControlWindows?, displayID: UInt32) async -> Reading {
        guard let lease = InputOperations.gate.acquire() else { return .failed(busyMessage) }
        defer { InputOperations.gate.release(lease) }
        switch await open(item, controls: controls, displayID: displayID) {
        case .refused(let reason):
            return .failed(reason)
        case .nothingOpened:
            return .nothingOpened
        case .opened(let pid, let menuWindows):
            let reading = await describedMenu(pid: pid)
            await close(pid: pid, menuWindows: menuWindows, item: item)
            switch reading {
            case .menu(let rows): return .menu(rows)
            case .noMenu: return .unreadable
            case .failed(let reason): return .failed(reason)
            }
        }
    }

    /// Opens the menu once more and presses the row. Returns why it could not, or nil once the app accepted it.
    static func press(_ action: MenuAction, of item: BarItem, controls: ControlWindows?, displayID: UInt32) async -> String? {
        guard let lease = InputOperations.gate.acquire() else { return busyMessage }
        defer { InputOperations.gate.release(lease) }
        switch await open(item, controls: controls, displayID: displayID) {
        case .refused(let reason):
            return reason
        case .nothingOpened:
            return "应用这次没有打开右键菜单，未执行。"
        case .opened(let pid, let menuWindows):
            _ = await describedMenu(pid: pid)
            let failure = await AccessibilityClient.shared.press(action, in: .openMenu(pid: pid))
            // A pressed row closes the menu; one that was not pressed leaves it open.
            if failure != nil { await close(pid: pid, menuWindows: menuWindows, item: item) }
            return failure
        }
    }

    private static let busyMessage = "正在移动图标，请稍后再点。"

    private static func open(_ item: BarItem, controls: ControlWindows?, displayID: UInt32) async -> Opening {
        guard let window = item.windowID else { return .refused("找不到图标的窗口，请重新打开面板。") }
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == item.bundleID }) else {
            return .refused("应用已经退出。")
        }
        guard let controls, let live = MenuBarMover.liveControls(controls),
              MenuBarRowState(row: live.toggle.frame, isDrawn: live.toggle.isDrawn, display: CGDisplayBounds(displayID)) == .shown else {
            trace(item, "not clicked: the menu bar is not shown")
            return .refused("菜单栏现在没有显示，右键菜单无法打开。")
        }
        let pid = app.processIdentifier
        let before = AccessibilityClient.menuWindowIDs(pid: pid)
        guard await ItemWindowClick.rightClick(window: window) else { return .refused("图标已经离开菜单栏，请重新打开面板。") }
        let startedAt = Date()
        while Date().timeIntervalSince(startedAt) < openTimeout {
            let opened = AccessibilityClient.menuWindowIDs(pid: pid).subtracting(before)
            if !opened.isEmpty {
                trace(item, "menu opened in \(Int(Date().timeIntervalSince(startedAt) * 1000))ms windows=\(opened)")
                return .opened(pid: pid, menuWindows: opened)
            }
            try? await Task.sleep(nanoseconds: openPoll)
        }
        trace(item, "nothing opened within \(openTimeout)s")
        return .nothingOpened
    }

    private static func describedMenu(pid: pid_t) async -> MenuReading {
        let startedAt = Date()
        while true {
            let reading = await AccessibilityClient.shared.readMenu(in: .openMenu(pid: pid))
            guard case .noMenu = reading, Date().timeIntervalSince(startedAt) < describeTimeout else { return reading }
            try? await Task.sleep(nanoseconds: describePoll)
        }
    }

    /// Cancels the menu through Accessibility, and with Escape to the app alone if it is still up: a menu left
    /// open off screen would swallow the user's next click.
    private static func close(pid: pid_t, menuWindows: Set<CGWindowID>, item: BarItem) async {
        let isCancelled = await AccessibilityClient.shared.cancelOpenMenu(pid: pid)
        try? await Task.sleep(nanoseconds: closeCheckDelay)
        guard !AccessibilityClient.menuWindowIDs(pid: pid).isDisjoint(with: menuWindows) else { return }
        trace(item, "menu still open after cancel accepted=\(isCancelled); sending Escape to pid=\(pid)")
        ItemWindowClick.pressEscape(in: pid)
    }

    private static func trace(_ item: BarItem, _ message: String) {
        Log.panel.info("context menu \(item.bundleID)#\(item.id.slot) \(message)")
    }
}
