import AppKit
import ApplicationServices
import CoreGraphics

// Builds, for every third-party status item, a matrix of what a left and a right click open: really, in the
// menu bar; through the panel's current route; and, for a hidden item, through event deliveries that move
// neither the pointer nor the separator. Deliberately separate from GlassBar; only run after explicit approval.
//
// Usage:
//   status-matrix-probe [--apps BUNDLE,BUNDLE] [--no-pointer] [--observe SECONDS] [--out FILE]
//   status-matrix-probe --summarize FILE [FILE...]
//
// Run it twice: once with GlassBar's master switch off, so every item is visible and the real clicks give the
// baseline, and once with the items collapsed, for the hidden deliveries. Then summarize both files together.
// Every step closes what it opened; what could not be closed is listed in the results.

private let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
private let menuWindowLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
private let sampleInterval: TimeInterval = 0.1
private let buttonHoldInterval: TimeInterval = 0.03
private let pointerSettleInterval: TimeInterval = 0.05
private let cleanupInterval: TimeInterval = 0.4
private let stepGap: TimeInterval = 0.5
private let messagingTimeout: Float = 1
private let escapeKeyCode: CGKeyCode = 53
private let frameTolerance: CGFloat = 1
private let maximumTracedTitles = 6
private let controlCenterBundleID = "com.apple.controlcenter"
/// The raw event field that names a window besides the two public window fields. GlassBar's moves name the moved
/// item there and leave the public fields to the system.
private let rawWindowField = unsafeBitCast(UInt32(0x33), to: CGEventField.self)
private let excludedBundlePrefixes = ["com.apple.", "com.wolffycode.glassbar"]

// MARK: Options

struct ProbeError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    var apps: Set<String>?
    var usesPointer = true
    /// Also tries the click on a hidden item through the session stream, which moves the pointer to the screen's
    /// edge and may click what sits there.
    var usesSessionClicks = false
    var observeSeconds: TimeInterval = 1.5
    var outputPath = "build/StatusMatrix/results-\(Int(Date().timeIntervalSince1970)).jsonl"
    var summarized: [String] = []

    static let usage = """
    Usage: status-matrix-probe [--apps BUNDLE,BUNDLE] [--no-pointer] [--with-session-clicks] [--observe SECONDS] [--out FILE]
           status-matrix-probe --summarize FILE [FILE...]
    """

    static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var remaining = arguments[...]
        while let flag = remaining.popFirst() {
            switch flag {
            case "--apps":
                guard let value = remaining.popFirst() else { throw ProbeError(description: usage) }
                options.apps = Set(value.split(separator: ",").map(String.init))
            case "--no-pointer":
                options.usesPointer = false
            case "--with-session-clicks":
                options.usesSessionClicks = true
            case "--observe":
                guard let value = remaining.popFirst().flatMap(TimeInterval.init) else { throw ProbeError(description: usage) }
                options.observeSeconds = value
            case "--out":
                guard let value = remaining.popFirst() else { throw ProbeError(description: usage) }
                options.outputPath = value
            case "--summarize":
                options.summarized = Array(remaining)
                guard !options.summarized.isEmpty else { throw ProbeError(description: usage) }
                return options
            default:
                throw ProbeError(description: usage)
            }
        }
        return options
    }
}

// MARK: Output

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
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else {
            print("unserializable record for stage \(stage)")
            return
        }
        handle.write(data)
        handle.write(Data("\n".utf8))
        print(String(decoding: data, as: UTF8.self))
        fflush(stdout)
    }
}

func describe(_ rect: CGRect) -> String {
    "x=\(Int(rect.minX)) y=\(Int(rect.minY)) w=\(Int(rect.width)) h=\(Int(rect.height))"
}

// MARK: Reading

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

func framesAgree(_ first: CGRect, _ second: CGRect) -> Bool {
    abs(first.minX - second.minX) <= frameTolerance && abs(first.minY - second.minY) <= frameTolerance
        && abs(first.width - second.width) <= frameTolerance && abs(first.height - second.height) <= frameTolerance
}

struct ShownWindow {
    let id: CGWindowID
    let ownerPID: pid_t
    let owner: String
    let level: Int
    let frame: CGRect

    var isMenu: Bool { level >= menuWindowLevel }
    var json: [String: Any] {
        ["id": id, "ownerPID": ownerPID, "owner": owner, "level": level, "frame": describe(frame), "isMenu": isMenu]
    }
}

/// Every window on screen except status items, which move whenever the menu bar is laid out, and this probe's.
func shownWindows() -> [CGWindowID: ShownWindow] {
    let records = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    var result: [CGWindowID: ShownWindow] = [:]
    for record in records {
        guard let id = record[kCGWindowNumber as String] as? CGWindowID,
              let ownerPID = record[kCGWindowOwnerPID as String] as? Int,
              ownerPID != Int(ProcessInfo.processInfo.processIdentifier),
              let level = record[kCGWindowLayer as String] as? Int, level != statusWindowLevel,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
        result[id] = ShownWindow(id: id, ownerPID: pid_t(ownerPID), owner: record[kCGWindowOwnerName as String] as? String ?? "",
                                 level: level, frame: frame)
    }
    return result
}

struct StatusWindow {
    let id: CGWindowID
    let frame: CGRect
    let isDrawn: Bool
}

func statusWindows() -> [StatusWindow] {
    let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    return records.compactMap { record in
        guard (record[kCGWindowLayer as String] as? Int) == statusWindowLevel,
              let id = record[kCGWindowNumber as String] as? CGWindowID,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return StatusWindow(id: id, frame: frame, isDrawn: record[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}

func isOnAnyDisplay(_ point: CGPoint) -> Bool {
    var count: UInt32 = 0
    var display: CGDirectDisplayID = 0
    CGGetDisplaysWithPoint(point, 1, &display, &count)
    return count > 0
}

struct Item {
    let bundleID: String
    let appName: String
    let pid: pid_t
    let slot: Int
    let element: AXUIElement
    let frame: CGRect
    let window: StatusWindow?
    let menuTitles: [String]?

    var key: String { "\(bundleID)#\(slot)" }
    var centre: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    var isVisible: Bool { (window?.isDrawn ?? false) && isOnAnyDisplay(centre) }
    var hasMenu: Bool { menuTitles != nil }
}

func menuTitles(of item: AXUIElement) -> [String]? {
    let children = attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    guard let menu = children.first(where: { (attribute($0, kAXRoleAttribute) as? String) == kAXMenuRole }) else { return nil }
    let rows = attribute(menu, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return rows.map { attribute($0, kAXTitleAttribute) as? String ?? "" }
}

func readItems(only apps: Set<String>?) -> [Item] {
    let windows = statusWindows()
    var items: [Item] = []
    for app in NSWorkspace.shared.runningApplications {
        guard let bundleID = app.bundleIdentifier,
              !excludedBundlePrefixes.contains(where: bundleID.hasPrefix),
              apps.map({ $0.contains(bundleID) }) ?? true else { continue }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        guard let bar = attribute(application, kAXExtrasMenuBarAttribute),
              let children = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { continue }
        for (slot, element) in children.enumerated() {
            AXUIElementSetMessagingTimeout(element, messagingTimeout)
            guard let itemFrame = frame(of: element) else { continue }
            let window = windows
                .filter { abs($0.frame.midY - itemFrame.midY) <= itemFrame.height }
                .min { abs($0.frame.midX - itemFrame.midX) < abs($1.frame.midX - itemFrame.midX) }
            items.append(Item(bundleID: bundleID, appName: app.localizedName ?? bundleID, pid: app.processIdentifier,
                              slot: slot, element: element, frame: itemFrame, window: window, menuTitles: menuTitles(of: element)))
        }
    }
    return items.sorted { $0.frame.minX < $1.frame.minX }
}

// MARK: Acting

/// Where the pointer was when the probe started; put back on exit, also after Control-C.
private var originalPointer = CGPoint.zero

func pointerLocation() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

func mouseEvents(_ button: CGMouseButton, at point: CGPoint) -> (CGEvent, CGEvent)? {
    let isLeft = button == .left
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(mouseEventSource: source, mouseType: isLeft ? .leftMouseDown : .rightMouseDown, mouseCursorPosition: point, mouseButton: button),
          let up = CGEvent(mouseEventSource: source, mouseType: isLeft ? .leftMouseUp : .rightMouseUp, mouseCursorPosition: point, mouseButton: button) else { return nil }
    down.setIntegerValueField(.mouseEventClickState, value: 1)
    up.setIntegerValueField(.mouseEventClickState, value: 1)
    return (down, up)
}

/// A real click, the way a hand makes it: the pointer goes to the item and the button goes through the HID system.
func realClick(_ button: CGMouseButton, at point: CGPoint) -> [String: Any] {
    guard let (down, up) = mouseEvents(button, at: point) else { return ["sent": false] }
    CGWarpMouseCursorPosition(point)
    Thread.sleep(forTimeInterval: pointerSettleInterval)
    down.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: buttonHoldInterval)
    up.post(tap: .cghidEventTap)
    return ["sent": true, "point": "x=\(point.x) y=\(point.y)"]
}

/// A click delivered to one process only; the pointer stays where it is.
func postedClick(_ button: CGMouseButton, at point: CGPoint, to pid: pid_t, windowID: CGWindowID?) -> [String: Any] {
    guard let (down, up) = mouseEvents(button, at: point) else { return ["sent": false] }
    if let windowID {
        for event in [down, up] {
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(windowID))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(windowID))
        }
    }
    down.postToPid(pid)
    Thread.sleep(forTimeInterval: buttonHoldInterval)
    up.postToPid(pid)
    return ["sent": true, "pid": pid, "windowField": windowID.map { Int($0) } ?? -1]
}

/// A click on a hidden item delivered the way GlassBar delivers its moves, but without Command and without any drag,
/// so that nothing can be moved or removed: press and release at the same point, naming the item's window in the
/// raw field 0x33 only, sent to Control Center, which owns the status item windows, and to the item's app. It is
/// never put into the session stream, so the pointer stays where it is and nothing under it is clicked.
func namedWindowClick(_ button: CGMouseButton, on item: Item, controlCenter: pid_t?) -> [String: Any] {
    guard let window = item.window?.id, let (down, up) = namedWindowEvents(button, on: item, window: window) else { return ["sent": false] }
    let targets = [controlCenter, item.pid].compactMap { $0 }
    for target in targets { down.postToPid(target) }
    Thread.sleep(forTimeInterval: buttonHoldInterval)
    for target in targets { up.postToPid(target) }
    return ["sent": true, "targets": targets.map { Int($0) }, "window0x33": Int(window)]
}

/// The same click also put into the session stream, as GlassBar's moves are. The session stream moves the
/// pointer to the screen's edge nearest the hidden item, so this may click whatever sits there; it runs only with
/// --with-session-clicks, after the variant that cannot.
func namedWindowSessionClick(_ button: CGMouseButton, on item: Item, controlCenter: pid_t?) -> [String: Any] {
    guard let window = item.window?.id, let (down, up) = namedWindowEvents(button, on: item, window: window) else { return ["sent": false] }
    let ownProcess = ProcessInfo.processInfo.processIdentifier
    down.post(tap: .cgSessionEventTap)
    down.postToPid(ownProcess)
    Thread.sleep(forTimeInterval: buttonHoldInterval)
    up.post(tap: .cgSessionEventTap)
    up.postToPid(ownProcess)
    if let controlCenter { up.postToPid(controlCenter) }
    return ["sent": true, "window0x33": Int(window)]
}

/// Press and release at the item's own centre with no modifier at all: a status item is dragged only with Command.
func namedWindowEvents(_ button: CGMouseButton, on item: Item, window: CGWindowID) -> (CGEvent, CGEvent)? {
    guard let (down, up) = mouseEvents(button, at: item.centre) else { return nil }
    for event in [down, up] {
        event.flags = []
        event.setIntegerValueField(rawWindowField, value: Int64(window))
    }
    return (down, up)
}

func postEscape(to pid: pid_t?) {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: false) else { return }
    if let pid {
        down.postToPid(pid)
        up.postToPid(pid)
    } else {
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}

/// Closes what a step opened: Escape to its owner, then Escape through the keyboard for a menu that is still up,
/// then the close button of a window that is still up. Returns what is still open.
func closeOpened(_ opened: [ShownWindow]) -> [ShownWindow] {
    guard !opened.isEmpty else { return [] }
    for pid in Set(opened.map(\.ownerPID)) { postEscape(to: pid) }
    Thread.sleep(forTimeInterval: cleanupInterval)
    var remaining = opened.filter { shownWindows()[$0.id] != nil }
    if remaining.contains(where: \.isMenu) {
        postEscape(to: nil)
        Thread.sleep(forTimeInterval: cleanupInterval)
        remaining = remaining.filter { shownWindows()[$0.id] != nil }
    }
    for window in remaining {
        let application = AXUIElementCreateApplication(window.ownerPID)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        let axWindows = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let match = axWindows.first(where: { frame(of: $0).map { framesAgree($0, window.frame) } ?? false }),
              let closeButton = attribute(match, kAXCloseButtonAttribute) else { continue }
        AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
    }
    Thread.sleep(forTimeInterval: cleanupInterval)
    return remaining.filter { shownWindows()[$0.id] != nil }
}

struct Observation {
    let opened: [ShownWindow]
    let subroles: [CGWindowID: String]
}

/// Watches for windows that were not on screen before: new ones, and ones the app kept and only showed now.
func observe(for seconds: TimeInterval, since before: [CGWindowID: ShownWindow]) -> Observation {
    var opened: [CGWindowID: ShownWindow] = [:]
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        for (id, window) in shownWindows() where before[id] == nil && opened[id] == nil {
            opened[id] = window
        }
        Thread.sleep(forTimeInterval: sampleInterval)
    }
    var subroles: [CGWindowID: String] = [:]
    for window in opened.values where !window.isMenu {
        let application = AXUIElementCreateApplication(window.ownerPID)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        let axWindows = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let match = axWindows.first(where: { frame(of: $0).map { framesAgree($0, window.frame) } ?? false }) {
            subroles[window.id] = attribute(match, kAXSubroleAttribute) as? String ?? "none"
        }
    }
    return Observation(opened: opened.values.sorted { $0.id < $1.id }, subroles: subroles)
}

/// One line for the matrix: what opened and whose it was.
func summary(of observation: Observation, for item: Item) -> String {
    guard !observation.opened.isEmpty else { return "nothing" }
    return observation.opened.map { window in
        let kind = window.isMenu ? "menu" : "window \(observation.subroles[window.id] ?? "?")"
        let owner = window.ownerPID == item.pid ? "" : " OTHER APP \(window.owner)"
        return "\(kind) \(Int(window.frame.width))x\(Int(window.frame.height))\(owner)"
    }.joined(separator: " + ")
}

// MARK: Steps

struct Step {
    let name: String
    let button: CGMouseButton
    let movesPointer: Bool
    let act: (Item) -> [String: Any]
}

func run(_ step: Step, on item: Item, options: Options, output: Output) {
    let pointerBefore = pointerLocation()
    let before = shownWindows()
    // Windows an app already had, shown or not, are never closed: one that a step brought on screen is hidden
    // again with its app, and only if that app showed no ordinary window before the step.
    let existing = Set((CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? [])
        .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    var record = step.act(item)
    let observation = observe(for: options.observeSeconds, since: before)
    let leftOpen = closeOpened(observation.opened.filter { !existing.contains($0.id) })
    let ownersShownBefore = Set(before.values.filter { $0.level == 0 }.map(\.ownerPID))
    let shownAgain = Set(observation.opened.filter { existing.contains($0.id) && $0.level == 0 }.map(\.ownerPID))
    var hiddenAgain: [String] = []
    for pid in shownAgain.subtracting(ownersShownBefore) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
        app.hide()
        hiddenAgain.append(app.localizedName ?? "pid \(pid)")
        Thread.sleep(forTimeInterval: cleanupInterval)
    }
    if step.movesPointer {
        CGWarpMouseCursorPosition(pointerBefore)
    }
    let pointerAfter = pointerLocation()
    record["item"] = item.key
    record["app"] = item.appName
    record["step"] = step.name
    record["button"] = step.button == .left ? "left" : "right"
    record["opened"] = observation.opened.map { window -> [String: Any] in
        var json = window.json
        json["subrole"] = observation.subroles[window.id] ?? ""
        json["ownedByItemApp"] = window.ownerPID == item.pid
        return json
    }
    record["summary"] = summary(of: observation, for: item)
    record["leftOpen"] = leftOpen.map(\.json)
    record["appsHiddenAgain"] = hiddenAgain
    record["pointerMoved"] = abs(pointerAfter.x - pointerBefore.x) > frameTolerance || abs(pointerAfter.y - pointerBefore.y) > frameTolerance
    output.emit("step", record)
    Thread.sleep(forTimeInterval: stepGap)
}

func steps(for item: Item, options: Options, controlCenterPID: pid_t?) -> [Step] {
    var steps: [Step] = []
    let buttons: [CGMouseButton] = [.left, .right]
    if item.isVisible, options.usesPointer {
        for button in buttons {
            steps.append(Step(name: "baseline", button: button, movesPointer: true) { realClick(button, at: $0.centre) })
        }
    }
    // The panel's current route: an item that owns a menu shows it on either button; otherwise a left click is
    // an Accessibility press and a right click does nothing.
    if !item.hasMenu {
        steps.append(Step(name: "panel", button: .left, movesPointer: false) { item in
            ["result": AXUIElementPerformAction(item.element, kAXPressAction as CFString).rawValue]
        })
    }
    guard !item.isVisible else { return steps }
    for button in buttons {
        steps.append(Step(name: "hidden-app-window", button: button, movesPointer: false) {
            postedClick(button, at: $0.centre, to: $0.pid, windowID: $0.window?.id)
        })
        steps.append(Step(name: "hidden-app", button: button, movesPointer: false) {
            postedClick(button, at: $0.centre, to: $0.pid, windowID: nil)
        })
        if let controlCenterPID {
            steps.append(Step(name: "hidden-controlcenter-window", button: button, movesPointer: false) {
                postedClick(button, at: $0.centre, to: controlCenterPID, windowID: $0.window?.id)
            })
        }
        steps.append(Step(name: "hidden-named-window", button: button, movesPointer: false) {
            namedWindowClick(button, on: $0, controlCenter: controlCenterPID)
        })
        if options.usesSessionClicks {
            steps.append(Step(name: "hidden-named-window-session", button: button, movesPointer: true) {
                namedWindowSessionClick(button, on: $0, controlCenter: controlCenterPID)
            })
        }
    }
    return steps
}

func probe(_ options: Options) throws {
    let startedAt = Date()
    let output = try Output(path: options.outputPath)
    originalPointer = pointerLocation()
    signal(SIGINT) { _ in
        CGWarpMouseCursorPosition(originalPointer)
        exit(130)
    }
    let controlCenterPID = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == controlCenterBundleID }?.processIdentifier
    output.emit("environment", ["accessibilityTrusted": AXIsProcessTrusted(), "postEventAccess": CGPreflightPostEventAccess(),
                                "controlCenterPID": controlCenterPID.map { Int($0) } ?? -1, "usesPointer": options.usesPointer,
                                "pointer": "x=\(originalPointer.x) y=\(originalPointer.y)"])
    guard AXIsProcessTrusted() else { throw ProbeError(description: "The terminal running this needs Accessibility permission") }

    let items = readItems(only: options.apps)
    for item in items {
        output.emit("item", ["item": item.key, "app": item.appName, "pid": item.pid, "frame": describe(item.frame),
                             "visible": item.isVisible, "window": item.window.map { Int($0.id) } ?? -1,
                             "hasMenu": item.hasMenu, "menuRows": item.menuTitles?.count ?? 0,
                             "menuTitles": Array((item.menuTitles ?? []).prefix(maximumTracedTitles)),
                             "actions": actionNames(of: item.element)])
        for step in steps(for: item, options: options, controlCenterPID: controlCenterPID) {
            run(step, on: item, options: options, output: output)
        }
    }
    CGWarpMouseCursorPosition(originalPointer)
    output.emit("done", ["items": items.count, "seconds": Int(Date().timeIntervalSince(startedAt))])
    print(matrix(from: [options.outputPath]))
}

func actionNames(of element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
    return names as? [String] ?? []
}

// MARK: Summary

/// One page: a row per item, merging any number of result files, typically one run with every item visible and
/// one with the items collapsed.
func matrix(from paths: [String]) -> String {
    var items: [String: [String: Any]] = [:]
    var cells: [String: [String: String]] = [:]
    var order: [String] = []
    for path in paths {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
        for line in text.split(separator: "\n") {
            guard let record = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let item = record["item"] as? String else { continue }
            if record["stage"] as? String == "item" {
                if items[item] == nil { order.append(item) }
                items[item, default: [:]].merge(record) { first, _ in first }
            } else if let step = record["step"] as? String, let button = record["button"] as? String {
                cells[item, default: [:]]["\(step) \(button)"] = record["summary"] as? String
            }
        }
    }
    var lines = ["| 图标 | AXMenu | 基线左键 | 基线右键 | 面板左键 | 面板右键 | 左键一致 | 收起时可触发的投递 |",
                 "|---|---|---|---|---|---|---|---|"]
    for key in order {
        let info = items[key] ?? [:]
        let row = cells[key] ?? [:]
        let hasMenu = info["hasMenu"] as? Bool ?? false
        let menu = hasMenu ? "\(info["menuRows"] ?? 0) 行" : "无"
        let panelLeft = hasMenu ? "菜单 \(info["menuRows"] ?? 0) 行" : (row["panel left"] ?? "未测")
        let panelRight = hasMenu ? "菜单 \(info["menuRows"] ?? 0) 行" : "不响应"
        let baselineLeft = row["baseline left"] ?? "未测"
        let baselineRight = row["baseline right"] ?? "未测"
        let agrees: String
        if baselineLeft == "未测" { agrees = "?" }
        else if hasMenu { agrees = baselineLeft.hasPrefix("menu") && !baselineLeft.contains("OTHER APP") ? "是" : "否" }
        else { agrees = baselineLeft == panelLeft ? "是" : "否（\(panelLeft)）" }
        let deliveries = row.filter { $0.key.hasPrefix("hidden-") && $0.value != "nothing" && !$0.value.contains("OTHER APP") }
            .map { "\($0.key): \($0.value)" }.sorted()
        let name = info["app"] as? String ?? key
        lines.append("| \(name) | \(menu) | \(baselineLeft) | \(baselineRight) | \(panelLeft) | \(panelRight) | \(agrees) | \(deliveries.isEmpty ? "无" : deliveries.joined(separator: "; ")) |")
    }
    lines.append("")
    lines.append("尺寸为宽x高。OTHER APP 表示打开的东西不属于该图标的应用。")
    return lines.joined(separator: "\n")
}

// MARK: Main

do {
    let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
    if !options.summarized.isEmpty {
        print(matrix(from: options.summarized))
    } else {
        try probe(options)
        let summaryPath = (options.outputPath as NSString).deletingPathExtension + ".md"
        try matrix(from: [options.outputPath]).write(toFile: summaryPath, atomically: true, encoding: .utf8)
        print("summary: \(summaryPath)")
    }
} catch {
    CGWarpMouseCursorPosition(originalPointer)
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
