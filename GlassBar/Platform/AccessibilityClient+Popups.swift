import AppKit
import ApplicationServices
import GlassBarCore

/// Presses a status item where it is, hidden or not, and finds and moves the window its app opens.
/// Frames are in the top-left-origin screen coordinates that Accessibility and the window list share.
extension AccessibilityClient {
    /// A window the app showed after its item was pressed.
    struct OpenedWindow {
        /// Nil for a window the app does not describe to Accessibility.
        let element: AXUIElement?
        let frame: CGRect
        let subrole: String?
        let kind: OpenedWindowKind
        let isMovable: Bool
    }

    /// The app's windows just before a press, to tell what the press opened.
    struct WindowsBeforePress {
        fileprivate let elements: [AXUIElement]
        fileprivate let shownWindowIDs: Set<CGWindowID>
    }

    private static let popupTimeout: Float = 0.5
    /// A listed window is the Accessibility window whose frame agrees this closely.
    private static let frameMatchTolerance: CGFloat = 1

    func windowsBeforePress(pid: pid_t) async -> WindowsBeforePress {
        await onInteractionQueue {
            WindowsBeforePress(elements: Self.windowElements(pid: pid), shownWindowIDs: Set(Self.shownWindows(pid: pid).keys))
        }
    }

    /// Presses the item through Accessibility. Returns why it could not, or nil once the app has the press.
    func pressInPlace(_ item: BarItem, apps: [NSRunningApplication]) async -> String? {
        await onInteractionQueue {
            guard let element = Self.statusElement(of: item, apps: apps) else {
                return "图标已经离开菜单栏或被应用重建，请重新打开面板。"
            }
            AXUIElementSetMessagingTimeout(element, Self.popupTimeout)
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            switch result {
            case .success:
                return nil
            case .cannotComplete:
                // Delivered; the app is still busy opening what the press asked for.
                Log.panel.info("press of \(item.bundleID)#\(item.id.slot) delivered; the app is still busy with it")
                return nil
            default:
                return "应用没有接受按下图标（辅助功能错误 \(result.rawValue)）。"
            }
        }
    }

    /// The window the press opened, if one has appeared: a window Accessibility did not list before, or one
    /// the window list shows now that was hidden before. Apps often keep their popup window and only show it.
    /// A window the list shows that Accessibility does not describe at all, as WeChat's main window, counts too.
    func openedWindow(pid: pid_t, since before: WindowsBeforePress) async -> OpenedWindow? {
        await onInteractionQueue {
            let elements = Self.windowElements(pid: pid)
            let newlyShown = Self.shownWindows(pid: pid).filter { !before.shownWindowIDs.contains($0.key) }.values
            let opened = elements.first { element in
                let isNew = !before.elements.contains { CFEqual($0, element) }
                guard !isNew else { return true }
                guard let frame = Self.frame(of: element) else { return false }
                return newlyShown.contains { Self.framesAgree($0.frame, frame) }
            }
            if let opened, let frame = Self.frame(of: opened) {
                var isSettable = DarwinBoolean(false)
                let settableResult = AXUIElementIsAttributeSettable(opened, kAXPositionAttribute as CFString, &isSettable)
                let subrole = Self.value(opened, kAXSubroleAttribute) as? String
                let level = newlyShown.first { Self.framesAgree($0.frame, frame) }?.level ?? 0
                return OpenedWindow(element: opened, frame: frame, subrole: subrole,
                                    kind: OpenedWindowKind(level: level, subrole: subrole ?? "", standardSubrole: kAXStandardWindowSubrole),
                                    isMovable: settableResult == .success && isSettable.boolValue)
            }
            guard let undescribed = newlyShown.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
            return OpenedWindow(element: nil, frame: undescribed.frame, subrole: nil,
                                kind: OpenedWindowKind(level: undescribed.level, subrole: nil, standardSubrole: kAXStandardWindowSubrole),
                                isMovable: false)
        }
    }

    /// The app's menus now on screen, by window: a menu it pops up appears among them.
    static func menuWindowIDs(pid: pid_t) -> Set<CGWindowID> {
        Set(shownWindows(pid: pid).filter { $0.value.level >= OpenedWindowKind.menuLevel }.keys)
    }

    /// Moves the window and returns where it ended up; nil once it is gone.
    func moveWindow(_ element: AXUIElement, to origin: CGPoint) async -> CGRect? {
        await onInteractionQueue {
            var position = origin
            guard let value = AXValueCreate(.cgPoint, &position) else { return Self.frame(of: element) }
            AXUIElementSetMessagingTimeout(element, Self.popupTimeout)
            let result = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
            if result != .success {
                Log.panel.info("moving an opened window to \(origin) failed: Accessibility error \(result.rawValue)")
            }
            return Self.frame(of: element)
        }
    }

    /// Where the window is while the app still shows it; nil once it is closed or hidden.
    func frameIfShown(_ element: AXUIElement, pid: pid_t) async -> CGRect? {
        await onInteractionQueue {
            guard Self.windowElements(pid: pid).contains(where: { CFEqual($0, element) }) else { return nil }
            return Self.frame(of: element)
        }
    }

    private func onInteractionQueue<Result>(_ work: @escaping () -> Result) async -> Result {
        await withCheckedContinuation { continuation in
            Self.interactionQueue.async { continuation.resume(returning: work()) }
        }
    }

    private static func windowElements(pid: pid_t) -> [AXUIElement] {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, popupTimeout)
        return value(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }

    /// The app's windows that the window list shows, apart from its status items, with their levels.
    private static func shownWindows(pid: pid_t) -> [CGWindowID: (frame: CGRect, level: Int)] {
        let records = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        var result: [CGWindowID: (frame: CGRect, level: Int)] = [:]
        for record in records {
            guard (record[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  let level = record[kCGWindowLayer as String] as? Int, level != statusLevel,
                  let id = record[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = record[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            result[id] = (frame, level)
        }
        return result
    }

    private static func framesAgree(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) <= frameMatchTolerance && abs(first.minY - second.minY) <= frameMatchTolerance
            && abs(first.width - second.width) <= frameMatchTolerance && abs(first.height - second.height) <= frameMatchTolerance
    }
}
