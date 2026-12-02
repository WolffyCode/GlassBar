import AppKit
import ApplicationServices
import CoreGraphics

// Tries, one after another, ways to open a status item's content without bringing the item back onto the
// menu bar and without moving the pointer. Deliberately separate from GlassBar; only run after explicit
// approval, because it presses the item and posts mouse and Escape events to the item's app.
//
// Usage: status-click-probe BUNDLE_ID [--slot N] [--methods axpress,left,right] [--observe SECONDS] [--no-move]
//
// For every method it prints, as JSON lines: what was sent and the result code, every window the app shows
// afterwards with its level and frame, whether Accessibility can move it under the pointer (and where it
// ended up), and whether the pointer moved. Escape is then posted to the app to close what opened.

private let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
/// Menus and popovers live above ordinary windows; this keeps the app's document windows out of the report.
private let floatingWindowLevel = 3
private let sampleInterval: TimeInterval = 0.1
private let buttonHoldInterval: TimeInterval = 0.03
private let cleanupDelay: TimeInterval = 0.6
private let methodGap: TimeInterval = 1.0
private let escapeKeyCode: CGKeyCode = 53
private let pointerTolerance: CGFloat = 1
/// How far below the menu bar a moved window is put, about where the GlassBar panel opens.
private let targetOffsetBelowMenuBar: CGFloat = 40
/// Menu bars are 24 to 37 points high; the target only needs to be roughly below it.
private let assumedMenuBarHeight: CGFloat = 30
private let messagingTimeout: Float = 1

struct ProbeError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    var bundleID = ""
    var slot = 0
    var methods = ["axpress", "left", "right"]
    var observeSeconds: TimeInterval = 2
    var movesWindows = true

    static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var remaining = arguments[...]
        guard let bundleID = remaining.popFirst(), !bundleID.hasPrefix("--") else {
            throw ProbeError(description: "Usage: status-click-probe BUNDLE_ID [--slot N] [--methods axpress,left,right] [--observe SECONDS] [--no-move]")
        }
        options.bundleID = bundleID
        while let flag = remaining.popFirst() {
            switch flag {
            case "--slot":
                guard let value = remaining.popFirst().flatMap(Int.init) else { throw ProbeError(description: "--slot needs a number") }
                options.slot = value
            case "--methods":
                guard let value = remaining.popFirst() else { throw ProbeError(description: "--methods needs a list") }
                options.methods = value.split(separator: ",").map(String.init)
            case "--observe":
                guard let value = remaining.popFirst().flatMap(TimeInterval.init) else { throw ProbeError(description: "--observe needs seconds") }
                options.observeSeconds = value
            case "--no-move":
                options.movesWindows = false
            default:
                throw ProbeError(description: "Unknown option \(flag)")
            }
        }
        let known: Set<String> = ["axpress", "left", "right"]
        guard options.methods.allSatisfy(known.contains) else { throw ProbeError(description: "Methods are axpress, left and right") }
        return options
    }
}

struct WindowRecord {
    let id: CGWindowID
    let ownerPID: pid_t
    let ownerName: String
    let level: Int
    let frame: CGRect
    let isOnScreen: Bool

    var json: [String: Any] {
        ["id": id, "ownerPID": ownerPID, "owner": ownerName, "level": level, "frame": describe(frame), "onScreen": isOnScreen]
    }
}

func emit(_ stage: String, _ fields: [String: Any]) {
    var record = fields
    record["stage"] = stage
    record["time"] = String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
    guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
          let line = String(data: data, encoding: .utf8) else {
        print("{\"stage\":\"\(stage)\",\"error\":\"unserializable record\"}")
        return
    }
    print(line)
    fflush(stdout)
}

func describe(_ rect: CGRect) -> String {
    "x=\(rect.minX) y=\(rect.minY) w=\(rect.width) h=\(rect.height)"
}

func describe(_ point: CGPoint) -> String {
    "x=\(point.x) y=\(point.y)"
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func frame(of element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero
    var extent = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return CGRect(origin: origin, size: extent)
}

func actionNames(of element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
    return names as? [String] ?? []
}

func windows() -> [WindowRecord] {
    let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    return records.compactMap { record in
        guard let id = record[kCGWindowNumber as String] as? CGWindowID,
              let ownerPID = record[kCGWindowOwnerPID as String] as? Int,
              let level = record[kCGWindowLayer as String] as? Int,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return WindowRecord(id: id, ownerPID: pid_t(ownerPID), ownerName: record[kCGWindowOwnerName as String] as? String ?? "",
                            level: level, frame: frame, isOnScreen: record[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}

/// The app's windows that are not status items: what a click may open.
func appWindows(pid: pid_t) -> [CGWindowID: WindowRecord] {
    let owned = windows().filter { $0.ownerPID == pid && $0.level != statusWindowLevel }
    return Dictionary(owned.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
}

/// The status window drawn for the item: the one whose centre is closest to the centre Accessibility reports.
func itemWindow(for itemFrame: CGRect) -> WindowRecord? {
    windows()
        .filter { $0.level == statusWindowLevel && abs($0.frame.midY - itemFrame.midY) <= itemFrame.height }
        .min { abs($0.frame.midX - itemFrame.midX) < abs($1.frame.midX - itemFrame.midX) }
}

func axWindows(of application: AXUIElement) -> [AXUIElement] {
    attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
}

func axWindowSummary(_ window: AXUIElement) -> [String: Any] {
    var settable = DarwinBoolean(false)
    let settableResult = AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &settable)
    return [
        "role": attribute(window, kAXRoleAttribute) as? String ?? "",
        "subrole": attribute(window, kAXSubroleAttribute) as? String ?? "",
        "title": attribute(window, kAXTitleAttribute) as? String ?? "",
        "frame": frame(of: window).map(describe) ?? "none",
        "positionSettable": settableResult == .success ? settable.boolValue : "error \(settableResult.rawValue)",
    ]
}

/// Just below the menu bar of the display the pointer is on, centred on the pointer: about where the panel sits.
func targetOrigin(for size: CGSize, pointer: CGPoint) -> CGPoint {
    var count: UInt32 = 0
    var displayID: CGDirectDisplayID = CGMainDisplayID()
    CGGetDisplaysWithPoint(pointer, 1, &displayID, &count)
    let display = CGDisplayBounds(displayID)
    return CGPoint(x: pointer.x - size.width / 2, y: display.minY + assumedMenuBarHeight + targetOffsetBelowMenuBar)
}

func moveWindow(_ window: AXUIElement, pointer: CGPoint) -> [String: Any] {
    guard let before = frame(of: window) else { return ["moved": false, "reason": "no frame"] }
    var origin = targetOrigin(for: before.size, pointer: pointer)
    guard let position = AXValueCreate(.cgPoint, &origin) else { return ["moved": false, "reason": "could not create value"] }
    let result = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    Thread.sleep(forTimeInterval: sampleInterval)
    let after = frame(of: window)
    return ["result": result.rawValue, "requested": describe(origin), "after": after.map(describe) ?? "none",
            "moved": after.map { abs($0.minX - origin.x) <= 2 && abs($0.minY - origin.y) <= 2 } ?? false]
}

func postClick(button: CGMouseButton, at point: CGPoint, windowID: CGWindowID?, pid: pid_t) -> [String: Any] {
    let isLeft = button == .left
    let downType: CGEventType = isLeft ? .leftMouseDown : .rightMouseDown
    let upType: CGEventType = isLeft ? .leftMouseUp : .rightMouseUp
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(mouseEventSource: source, mouseType: downType, mouseCursorPosition: point, mouseButton: button),
          let up = CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: point, mouseButton: button) else {
        return ["sent": false, "reason": "could not create events"]
    }
    for event in [down, up] {
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        if let windowID {
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(windowID))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(windowID))
        }
    }
    // Posting to the process delivers the events to the app alone; the pointer does not move.
    down.postToPid(pid)
    Thread.sleep(forTimeInterval: buttonHoldInterval)
    up.postToPid(pid)
    return ["sent": true, "point": describe(point), "windowField": windowID.map { Int($0) } ?? -1]
}

func postEscape(pid: pid_t) {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: false) else {
        emit("cleanup", ["escape": "could not create events"])
        return
    }
    down.postToPid(pid)
    up.postToPid(pid)
}

func pointerLocation() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

func run(_ options: Options) throws {
    guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == options.bundleID }) else {
        throw ProbeError(description: "\(options.bundleID) is not running")
    }
    let pid = app.processIdentifier
    emit("environment", ["pid": pid, "app": app.localizedName ?? "", "accessibilityTrusted": AXIsProcessTrusted(),
                         "postEventAccess": CGPreflightPostEventAccess(), "pointer": describe(pointerLocation())])
    guard AXIsProcessTrusted() else { throw ProbeError(description: "The terminal running this probe needs Accessibility permission") }

    let application = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(application, messagingTimeout)
    guard let bar = attribute(application, kAXExtrasMenuBarAttribute),
          let items = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
          items.indices.contains(options.slot) else {
        throw ProbeError(description: "\(options.bundleID) has no status item at slot \(options.slot)")
    }
    let item = items[options.slot]
    AXUIElementSetMessagingTimeout(item, messagingTimeout)
    let children = attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    let hasMenu = children.contains { (attribute($0, kAXRoleAttribute) as? String) == kAXMenuRole }
    guard let itemFrame = frame(of: item) else { throw ProbeError(description: "The item reports no frame") }
    let window = itemWindow(for: itemFrame)
    let centre = CGPoint(x: itemFrame.midX, y: itemFrame.midY)
    var displayCount: UInt32 = 0
    var display: CGDirectDisplayID = 0
    CGGetDisplaysWithPoint(centre, 1, &display, &displayCount)
    let isOnScreen = displayCount > 0
    emit("item", ["role": attribute(item, kAXRoleAttribute) as? String ?? "", "title": attribute(item, kAXTitleAttribute) as? String ?? "",
                  "frame": describe(itemFrame), "itemOnAnyScreen": isOnScreen, "actions": actionNames(of: item), "hasAXMenu": hasMenu,
                  "window": window?.json ?? [:]])

    for (index, method) in options.methods.enumerated() {
        if index > 0 { Thread.sleep(forTimeInterval: methodGap) }
        let windowsBefore = appWindows(pid: pid)
        let axWindowsBefore = axWindows(of: application).count
        let pointerBefore = pointerLocation()
        var sent: [String: Any]
        switch method {
        case "axpress":
            sent = ["result": AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue]
        case "left":
            sent = postClick(button: .left, at: centre, windowID: window?.id, pid: pid)
        default:
            sent = postClick(button: .right, at: centre, windowID: window?.id, pid: pid)
        }
        sent["method"] = method
        emit("sent", sent)

        var reported: Set<CGWindowID> = []
        let deadline = Date().addingTimeInterval(options.observeSeconds)
        while Date() < deadline {
            for (id, record) in appWindows(pid: pid) where windowsBefore[id] == nil && !reported.contains(id) {
                reported.insert(id)
                emit("new-window", ["method": method, "window": record.json,
                                    "aboveDocuments": record.level >= floatingWindowLevel])
            }
            Thread.sleep(forTimeInterval: sampleInterval)
        }
        let newAXWindows = Array(axWindows(of: application).dropFirst(axWindowsBefore))
        let focused = attribute(application, kAXFocusedWindowAttribute).map { $0 as! AXUIElement }
        var candidates = newAXWindows
        if candidates.isEmpty, !reported.isEmpty, let focused { candidates = [focused] }
        for window in candidates {
            var summary = axWindowSummary(window)
            summary["method"] = method
            if options.movesWindows { summary["move"] = moveWindow(window, pointer: pointerBefore) }
            emit("ax-window", summary)
        }
        let pointerAfter = pointerLocation()
        let pointerMoved = abs(pointerAfter.x - pointerBefore.x) > pointerTolerance || abs(pointerAfter.y - pointerBefore.y) > pointerTolerance
        emit("result", ["method": method, "newWindows": reported.count, "newAXWindows": newAXWindows.count,
                        "pointerBefore": describe(pointerBefore), "pointerAfter": describe(pointerAfter), "pointerMoved": pointerMoved])

        guard !reported.isEmpty else { continue }
        postEscape(pid: pid)
        Thread.sleep(forTimeInterval: cleanupDelay)
        let remaining = reported.filter { appWindows(pid: pid)[$0]?.isOnScreen == true }
        emit("cleanup", ["method": method, "stillOpen": remaining.map { Int($0) }])
    }
}

do {
    try run(try Options.parse(Array(CommandLine.arguments.dropFirst())))
} catch {
    emit("failed", ["error": String(describing: error)])
    exit(1)
}
