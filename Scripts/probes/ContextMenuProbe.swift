import AppKit
import ApplicationServices
import CoreGraphics

// Finds out, for status items without an Accessibility menu, how the right-click menu their app opens can be used
// from the panel. Deliberately separate from GlassBar; only run after explicit approval.
//
// Usage: context-menu-probe --apps BUNDLE[,BUNDLE] [--out FILE]
//
// Two right clicks per item, each made exactly as GlassBar makes it (no modifier, no drag, the item's window named
// in raw field 0x33, session stream and own process, release also to Control Center), so nothing can move or
// remove an item:
//   item-point    the click located at the item, as GlassBar sends it now; the menu opens off screen with the item.
//   target-point  the same click located inside a small window of this probe's own, on screen below the menu bar,
//                 where the panel icon would be. Should the system route by location instead of by the named
//                 window, the click lands in that window and nowhere else; the results say so.
// After each click every way of finding the open menu through Accessibility is tried and recorded, then the menu
// is closed with AXCancel, and with Escape to its app alone if it is still up. The pointer is put back.

private let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
private let menuWindowLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
private let rawWindowField = unsafeBitCast(UInt32(0x33), to: CGEventField.self)
private let controlCenterBundleID = "com.apple.controlcenter"
private let messagingTimeout: Float = 1
private let buttonHold: TimeInterval = 0.03
private let openTimeout: TimeInterval = 1.5
private let poll: TimeInterval = 0.015
private let settle: TimeInterval = 0.3
private let closeCheck: TimeInterval = 0.3
private let escapeKeyCode: CGKeyCode = 53
private let maximumWalk = 16
private let tracedTitles = 8
/// The catcher sits this far left of the main display's right edge and this far below its top.
private let catcherInset = CGPoint(x: 260, y: 60)
private let catcherSize: CGFloat = 40
/// A menu whose top-left corner is this close to the click counts as opened at the click.
private let atTargetTolerance: CGFloat = 60

struct ProbeError: Error, CustomStringConvertible {
    let description: String
}

final class Output {
    private let handle: FileHandle

    init(path: String) throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: path) else { throw ProbeError(description: "Cannot write \(path)") }
        self.handle = handle
    }

    func emit(_ stage: String, _ fields: [String: Any]) {
        var record = fields
        record["stage"] = stage
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        handle.write(data)
        handle.write(Data("\n".utf8))
        print(String(decoding: data, as: UTF8.self))
        fflush(stdout)
    }
}

func note(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}

func describe(_ rect: CGRect) -> String {
    "x=\(Int(rect.minX)) y=\(Int(rect.minY)) w=\(Int(rect.width)) h=\(Int(rect.height))"
}

/// Waits while letting the catcher window receive its events.
func pause(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

// MARK: Reading

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    AXUIElementSetMessagingTimeout(element, messagingTimeout)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func role(of element: AXUIElement) -> String {
    attribute(element, kAXRoleAttribute) as? String ?? "?"
}

func children(of element: AXUIElement) -> [AXUIElement] {
    attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func frame(of element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero
    var extent = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return CGRect(origin: origin, size: extent)
}

struct MenuWindow {
    let id: CGWindowID
    let frame: CGRect
}

func menuWindows(pid: pid_t) -> [CGWindowID: MenuWindow] {
    let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    var result: [CGWindowID: MenuWindow] = [:]
    for record in records {
        guard (record[kCGWindowOwnerPID as String] as? Int) == Int(pid),
              (record[kCGWindowIsOnscreen as String] as? Bool) == true,
              let level = record[kCGWindowLayer as String] as? Int, level >= menuWindowLevel,
              let id = record[kCGWindowNumber as String] as? CGWindowID,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
        result[id] = MenuWindow(id: id, frame: frame)
    }
    return result
}

struct Item {
    let bundleID: String
    let pid: pid_t
    let slot: Int
    let window: CGWindowID
    let frame: CGRect

    var key: String { "\(bundleID)#\(slot)" }
}

/// Items of the named apps that expose no Accessibility menu, each with the status window at its place.
func readItems(only apps: Set<String>) -> [Item] {
    let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    let statusWindows: [(CGWindowID, CGRect)] = records.compactMap { record in
        guard (record[kCGWindowLayer as String] as? Int) == statusWindowLevel,
              let id = record[kCGWindowNumber as String] as? CGWindowID,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return (id, frame)
    }
    var items: [Item] = []
    for app in NSWorkspace.shared.runningApplications {
        guard let bundleID = app.bundleIdentifier, apps.contains(bundleID) else { continue }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        guard let bar = attribute(application, kAXExtrasMenuBarAttribute) else { continue }
        for (slot, element) in children(of: bar as! AXUIElement).enumerated() {
            let hasMenu = children(of: element).contains { role(of: $0) == kAXMenuRole }
            guard !hasMenu, let itemFrame = frame(of: element),
                  let match = statusWindows.filter({ abs($0.1.midY - itemFrame.midY) <= itemFrame.height })
                    .min(by: { abs($0.1.midX - itemFrame.midX) < abs($1.1.midX - itemFrame.midX) }) else { continue }
            items.append(Item(bundleID: bundleID, pid: app.processIdentifier, slot: slot, window: match.0, frame: match.1))
        }
    }
    return items
}

/// What one way of looking for the open menu found.
func found(_ element: AXUIElement?) -> [String: Any] {
    guard let element else { return ["found": false] }
    let rows = children(of: element)
    return ["found": true, "role": role(of: element), "rows": rows.count,
            "titles": rows.prefix(tracedTitles).map { attribute($0, kAXTitleAttribute) as? String ?? "" },
            "frame": frame(of: element).map(describe) ?? "none"]
}

/// From any element inside a menu, up through submenus' rows to the top menu.
func topMenu(from start: AXUIElement?) -> AXUIElement? {
    guard var element = start else { return nil }
    var top: AXUIElement?
    for _ in 0..<maximumWalk {
        let current = role(of: element)
        if current == kAXMenuRole { top = element }
        guard current == kAXMenuRole || current == kAXMenuItemRole, let parent = attribute(element, kAXParentAttribute) else { break }
        element = parent as! AXUIElement
    }
    return top
}

func element(at point: CGPoint, in root: AXUIElement) -> AXUIElement? {
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &hit) == .success else { return nil }
    return hit
}

/// Every way of finding the open menu, so that one GlassBar can use for any app shows up.
func readStrategies(pid: pid_t, menu: MenuWindow) -> [String: Any] {
    let application = AXUIElementCreateApplication(pid)
    let systemWide = AXUIElementCreateSystemWide()
    let centre = CGPoint(x: menu.frame.midX, y: menu.frame.midY)
    let firstRow = CGPoint(x: menu.frame.midX, y: menu.frame.minY + 12)
    let focusedInApp = attribute(application, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement }
    let focusedSystemWide = attribute(systemWide, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement }
    let windows = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    return [
        "appChildren": found(children(of: application).first { role(of: $0) == kAXMenuRole }),
        "appChildRoles": children(of: application).map { role(of: $0) },
        "appFocused": found(topMenu(from: focusedInApp)),
        "appFocusedRole": focusedInApp.map(role) ?? "none",
        "systemWideFocused": found(topMenu(from: focusedSystemWide)),
        "systemWideFocusedRole": focusedSystemWide.map(role) ?? "none",
        "hitTestAppCentre": found(topMenu(from: element(at: centre, in: application))),
        "hitTestAppFirstRow": found(topMenu(from: element(at: firstRow, in: application))),
        "hitTestSystemWideCentre": found(topMenu(from: element(at: centre, in: systemWide))),
        "appWindowRoles": windows.map { "\(role(of: $0))/\(attribute($0, kAXSubroleAttribute) as? String ?? "")" },
    ]
}

// MARK: Acting

final class Catcher: NSWindow {
    private(set) var clicks: [String] = []

    override func rightMouseDown(with event: NSEvent) { clicks.append("rightMouseDown") }
    override func rightMouseUp(with event: NSEvent) { clicks.append("rightMouseUp") }
    override func mouseDown(with event: NSEvent) { clicks.append("mouseDown") }

    func reset() { clicks.removeAll() }
}

/// A small window of this probe's own on the main display below the menu bar: where a click located there lands
/// if the system routes it by location. Top-left-origin centre returned for the events.
func makeCatcher() -> (Catcher, CGPoint)? {
    guard let screen = NSScreen.screens.first else { return nil }
    let origin = NSPoint(x: screen.frame.maxX - catcherInset.x, y: screen.frame.maxY - catcherInset.y - catcherSize)
    let catcher = Catcher(contentRect: NSRect(origin: origin, size: NSSize(width: catcherSize, height: catcherSize)),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    catcher.level = .statusBar
    catcher.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.5)
    catcher.ignoresMouseEvents = false
    catcher.orderFrontRegardless()
    let centre = CGPoint(x: origin.x + catcherSize / 2, y: screen.frame.maxY - (origin.y + catcherSize / 2))
    return (catcher, centre)
}

func rightClick(window: CGWindowID, at point: CGPoint) -> Bool {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(mouseEventSource: source, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right),
          let up = CGEvent(mouseEventSource: source, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right) else { return false }
    for event in [down, up] {
        event.flags = []
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.setIntegerValueField(rawWindowField, value: Int64(window))
    }
    let ownProcess = ProcessInfo.processInfo.processIdentifier
    let controlCenter = NSRunningApplication.runningApplications(withBundleIdentifier: controlCenterBundleID).first?.processIdentifier
    down.post(tap: .cgSessionEventTap)
    down.postToPid(ownProcess)
    Thread.sleep(forTimeInterval: buttonHold)
    up.post(tap: .cgSessionEventTap)
    up.postToPid(ownProcess)
    if let controlCenter { up.postToPid(controlCenter) }
    return true
}

func escape(to pid: pid_t) {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: false) else { return }
    down.postToPid(pid)
    up.postToPid(pid)
}

/// AXCancel on the menu any strategy found, then Escape to the app alone. Returns what closed it.
func close(pid: pid_t, opened: Set<CGWindowID>) -> String {
    let isOpen = { !Set(menuWindows(pid: pid).keys).isDisjoint(with: opened) }
    let application = AXUIElementCreateApplication(pid)
    let menu = children(of: application).first { role(of: $0) == kAXMenuRole }
        ?? topMenu(from: attribute(application, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement })
    if let menu {
        let result = AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        pause(closeCheck)
        if !isOpen() { return "AXCancel" }
        note("AXCancel answered \(result.rawValue) and the menu stayed open")
    }
    escape(to: pid)
    pause(closeCheck)
    return isOpen() ? "STILL OPEN" : "Escape to app"
}

func step(_ name: String, item: Item, at point: CGPoint, catcher: Catcher, catcherCentre: CGPoint, output: Output) {
    let pointer = CGEvent(source: nil)?.location ?? .zero
    let before = Set(menuWindows(pid: item.pid).keys)
    catcher.reset()
    guard rightClick(window: item.window, at: point) else {
        output.emit("step", ["step": name, "item": item.key, "sent": false])
        return
    }
    var opened: MenuWindow?
    let startedAt = Date()
    while opened == nil, Date().timeIntervalSince(startedAt) < openTimeout {
        pause(poll)
        opened = menuWindows(pid: item.pid).values.first { !before.contains($0.id) }
    }
    let openedAfter = Int(Date().timeIntervalSince(startedAt) * 1000)
    pause(settle)
    var record: [String: Any] = ["step": name, "item": item.key, "pid": item.pid, "clickAt": "x=\(Int(point.x)) y=\(Int(point.y))",
                                 "catcherClicks": catcher.clicks]
    if let opened {
        let distance = hypot(opened.frame.minX - catcherCentre.x, opened.frame.minY - catcherCentre.y)
        record["menu"] = describe(opened.frame)
        record["openedAfterMs"] = openedAfter
        record["menuOnScreen"] = NSScreen.screens.contains { screen in
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let flipped = CGRect(x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            return flipped.intersects(opened.frame)
        }
        record["menuAtTarget"] = distance <= atTargetTolerance
        record["read"] = readStrategies(pid: item.pid, menu: opened)
        record["closedBy"] = close(pid: item.pid, opened: [opened.id])
    } else {
        record["menu"] = "none"
    }
    CGWarpMouseCursorPosition(pointer)
    output.emit("step", record)
    pause(settle)
}

func probe(apps: Set<String>, outputPath: String) throws {
    guard AXIsProcessTrusted() else { throw ProbeError(description: "The terminal running this needs Accessibility permission") }
    let output = try Output(path: outputPath)
    NSApplication.shared.setActivationPolicy(.accessory)
    guard let (catcher, catcherCentre) = makeCatcher() else { throw ProbeError(description: "No display") }
    pause(settle)
    let items = readItems(only: apps)
    output.emit("environment", ["items": items.map(\.key), "catcher": "x=\(Int(catcherCentre.x)) y=\(Int(catcherCentre.y))"])
    for item in items {
        // A slid-away menu bar would be pulled down by any click on it.
        guard item.frame.minY >= -1 else {
            output.emit("skipped", ["item": item.key, "reason": "menu bar row is slid away", "frame": describe(item.frame)])
            continue
        }
        output.emit("item", ["item": item.key, "window": item.window, "frame": describe(item.frame)])
        step("item-point", item: item, at: CGPoint(x: item.frame.midX, y: item.frame.midY), catcher: catcher, catcherCentre: catcherCentre, output: output)
        step("target-point", item: item, at: catcherCentre, catcher: catcher, catcherCentre: catcherCentre, output: output)
    }
    catcher.orderOut(nil)
    output.emit("done", [:])
}

var apps: Set<String> = []
var outputPath = "build/ContextMenu/results-\(Int(Date().timeIntervalSince1970)).jsonl"
var arguments = CommandLine.arguments.dropFirst()
while let flag = arguments.popFirst() {
    switch flag {
    case "--apps": apps = Set((arguments.popFirst() ?? "").split(separator: ",").map(String.init))
    case "--out": outputPath = arguments.popFirst() ?? outputPath
    default:
        print("Unknown option \(flag)")
        exit(2)
    }
}
guard !apps.isEmpty else {
    print("Usage: context-menu-probe --apps BUNDLE[,BUNDLE] [--out FILE]")
    exit(2)
}
do {
    try probe(apps: apps, outputPath: outputPath)
} catch {
    print(error)
    exit(1)
}
