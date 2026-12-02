import AppKit
import ApplicationServices
import GlassBarCore

/// Talks to other apps' status items through the Accessibility API.
///
/// Inventory reads happen on `queue` and menus on a queue of their own; the main thread only receives
/// finished values.
final class AccessibilityClient {
    static let shared = AccessibilityClient()

    /// Serial queue for all Accessibility requests, so a slow app cannot stall another request.
    let queue = DispatchQueue(label: "com.wolffycode.glassbar.accessibility", qos: .userInitiated)

    /// Delivers Accessibility notifications; lives on its own thread.
    private let observerRunLoop: RunLoop
    private var observers: [AXObserver] = []
    private var matcher = ItemWindowMatcher()

    private init() {
        let ready = DispatchSemaphore(value: 0)
        var runLoop: RunLoop?
        let thread = Thread {
            runLoop = RunLoop.current
            RunLoop.current.add(Port(), forMode: .default)
            ready.signal()
            while !Thread.current.isCancelled {
                RunLoop.current.run(mode: .default, before: .distantFuture)
            }
        }
        thread.name = "com.wolffycode.glassbar.ax-notifications"
        thread.qualityOfService = .utility
        thread.start()
        ready.wait()
        observerRunLoop = runLoop ?? RunLoop.current
    }

    var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system prompt the first time it is called.
    func requestTrust() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // MARK: Reading

    /// One status item as read through Accessibility, before it is matched to a window.
    struct RawItem {
        let bundleID: String
        let appName: String
        let slot: Int
        let title: String
        let instanceID: String
        /// Where the owning app says the item is. Entries the system keeps but never draws report none.
        let frame: CGRect?

        var key: ItemKey { ItemKey(bundleID: bundleID, slot: slot) }
        var observation: AXStatusItem { AXStatusItem(id: key, frame: frame, instanceID: instanceID) }
    }

    /// Reads every third-party status item and identifies them, together with GlassBar's own two, on one display.
    /// Blocks; call on `queue`.
    func readInventory(apps: [NSRunningApplication], controls: ControlItems?, displayID: UInt32) -> Inventory {
        let windowsBeforeRead = Self.statusWindows()
        var rawItems: [RawItem] = []
        for app in apps {
            guard ItemCatalogPolicy.includes(bundleID: app.bundleIdentifier, ownBundleID: Bundle.main.bundleIdentifier),
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  let bundleID = app.bundleIdentifier else { continue }
            let application = Self.application(app.processIdentifier)
            guard let bar = Self.extrasMenuBar(of: application), let children = Self.children(of: bar) else { continue }
            let name = app.localizedName ?? bundleID
            for (slot, child) in children.enumerated() {
                guard let item = Self.readRawItem(child, bundleID: bundleID, appName: name, slot: slot) else { continue }
                rawItems.append(item)
            }
        }

        let rows = Self.menuBarGeometries()
        let target = rows.first { $0.display.id == displayID }
        let observations = rawItems.map(\.observation) + (controls?.all ?? [])
        let resolution = matcher.resolve(observations: observations, rows: rows, targetDisplayID: displayID,
                                         windowsBeforeRead: windowsBeforeRead)
        // An item on no menu bar has nothing to show, hide or click; it is left out until it is back. Only an item
        // without a window counts, judged against the rows the window list reports, which sit above the screen
        // while a full-screen app has the menu bar slid away.
        let rowBands = rows.map(\.rowBand)
        let offMenuBar = rawItems.filter {
            resolution.matches[$0.key]?.window == nil && !MenuBarPresence.isOnMenuBar($0.frame, rows: rowBands)
        }
        for raw in offMenuBar {
            Log.accessibility.info("not on any menu bar: \(raw.appName) \(raw.bundleID)#\(raw.slot) ax[\(raw.frame.map { "\($0)" } ?? "none")]")
        }
        rawItems.removeAll { raw in offMenuBar.contains { $0.key == raw.key && $0.instanceID == raw.instanceID } }

        // Describing every item on every read is the trace's job only.
        if Log.isTracing {
            Self.traceRows(rows, resolution: resolution, targetDisplayID: displayID)
            for raw in rawItems {
                Self.traceMatch(resolution.matches[raw.key], of: raw.observation, label: "\(raw.appName) \(raw.bundleID)#\(raw.slot)")
            }
        }
        if let controls {
            if Log.isTracing {
                Self.traceMatch(resolution.matches[controls.toggle.id], of: controls.toggle, label: "GlassBar toggle")
                Self.traceMatch(resolution.matches[controls.separator.id], of: controls.separator, label: "GlassBar separator")
            }
        } else {
            Log.accessibility.error("GlassBar's own status items have no window yet")
        }

        let items = rawItems.map { Self.barItem($0, match: resolution.matches[$0.key], target: target) }
        return Inventory(items: items, windows: target?.windows ?? [],
                         controls: controls.flatMap { resolution.controlWindows(for: $0) },
                         itemsOffMenuBar: offMenuBar.map(\.key))
    }

    /// Re-reads one item right before it is clicked. The window the inventory identified stays this item's
    /// window while the item lives; fresh evidence may veto it but never substitutes another.
    /// Returns nil when the item is gone.
    func refreshedItem(_ item: BarItem, pid: pid_t, controls: ControlItems?, displayID: UInt32) async -> BarItem? {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.reread(item, pid: pid, controls: controls, displayID: displayID))
            }
        }
    }

    private func reread(_ item: BarItem, pid: pid_t, controls: ControlItems?, displayID: UInt32) -> BarItem? {
        guard let element = Self.itemElement(pid: pid, slot: item.id.slot),
              let raw = Self.readRawItem(element, bundleID: item.bundleID, appName: item.appName, slot: item.id.slot),
              raw.instanceID == item.instanceID else { return nil }
        let rows = Self.menuBarGeometries()
        let target = rows.first { $0.display.id == displayID }
        // A copy: this sample is too small to expose contested windows, so nothing is remembered from it.
        var trialMatcher = matcher
        let observations = [raw.observation] + (controls?.all ?? [])
        let fresh = trialMatcher.resolve(observations: observations, rows: rows, targetDisplayID: displayID).matches[item.id]
        let identified = target?.windows.first { $0.id == item.windowID }

        let match: WindowMatch
        if let fresh, let freshWindow = fresh.window, freshWindow.id != item.windowID {
            match = WindowMatch(window: nil, evidence: "fresh evidence points at window \(freshWindow.id) instead: \(fresh.evidence)")
        } else if let identified {
            match = WindowMatch(window: identified, evidence: "window held since the inventory: \(item.matchEvidence)")
        } else {
            match = WindowMatch(window: nil, evidence: "the identified window is no longer on this display's menu bar row")
        }
        Self.traceMatch(match, of: raw.observation, label: "before click \(raw.appName) \(raw.bundleID)#\(raw.slot)")
        return Self.barItem(raw, match: match, target: target)
    }

    static func menuBarGeometries() -> [MenuBarGeometry] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let result = ids.withUnsafeMutableBufferPointer { CGGetActiveDisplayList(count, $0.baseAddress, &count) }
        guard result == .success else {
            Log.accessibility.error("could not read displays: \(result.rawValue)")
            return []
        }
        let displays = ids.prefix(Int(count)).map { MenuBarDisplay(id: $0, frame: CGDisplayBounds($0)) }
        let windows = statusWindows()
        return displays.compactMap { MenuBarGeometry.resolve(displays: displays, primaryDisplayID: CGMainDisplayID(), windows: windows, selectedDisplayID: $0.id) }
    }

    static func menuBarGeometry(displayID: UInt32) -> MenuBarGeometry? {
        menuBarGeometries().first { $0.display.id == displayID }
    }

    static func statusWindows() -> [StatusWindow] {
        let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let level = Int(CGWindowLevelForKey(.statusWindow))
        return records.compactMap { record -> StatusWindow? in
            guard (record[kCGWindowLayer as String] as? Int) == level,
                  let id = record[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = record[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return StatusWindow(id: id, frame: frame, isDrawn: (record[kCGWindowIsOnscreen as String] as? Bool) ?? false)
        }
    }

    private static func barItem(_ raw: RawItem, match: WindowMatch?, target: MenuBarGeometry?) -> BarItem {
        let window = match?.window
        let state = target.map { ItemWindowMatcher.state(for: window, display: $0.display) } ?? .offScreen
        return BarItem(id: raw.key, bundleID: raw.bundleID, appName: raw.appName, title: raw.title,
                       frame: window?.frame, positionState: state, windowID: window?.id, instanceID: raw.instanceID,
                       matchEvidence: match?.evidence ?? "not resolved")
    }

    private static func traceRows(_ rows: [MenuBarGeometry], resolution: WindowMatchResolution, targetDisplayID: UInt32) {
        let summaries = rows.map { row in
            "display \(row.display.id): \(row.windows.count) windows y=\(row.windows.first?.frame.minY ?? 0) "
                + "right=\(row.rowRightEdge) centreMatches=\(resolution.rowMatchCounts[row.display.id] ?? 0)"
        }
        Log.accessibility.info("matching target=\(targetDisplayID) axRow=\(String(describing: resolution.sourceDisplayID)) rows[\(summaries.joined(separator: " | "))]")
    }

    /// One line per item, so a field report shows which window each item got, or why it got none.
    private static func traceMatch(_ match: WindowMatch?, of item: AXStatusItem, label: String) {
        let reported = item.frame.map { "x=\($0.minX) y=\($0.minY) w=\($0.width)" } ?? "none"
        guard let match, let window = match.window else {
            Log.accessibility.info("unmatched \(label) ax[\(reported)] reason=\(match?.evidence ?? "not resolved")")
            return
        }
        Log.accessibility.info("matched \(label) ax[\(reported)] window=\(window.id) [x=\(window.frame.minX) y=\(window.frame.minY) w=\(window.frame.width) drawn=\(window.isDrawn)] basis=\(match.evidence)")
    }

    private static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.5)
        return element
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    /// The part of an app that holds its status items.
    private static func extrasMenuBar(of application: AXUIElement) -> AXUIElement? {
        guard let raw = value(application, kAXExtrasMenuBarAttribute) else { return nil }
        return (raw as! AXUIElement)
    }

    private static func children(of element: AXUIElement) -> [AXUIElement]? {
        value(element, kAXChildrenAttribute) as? [AXUIElement]
    }

    static func itemElement(pid: pid_t, slot: Int) -> AXUIElement? {
        let application = application(pid)
        guard let bar = extrasMenuBar(of: application),
              let children = children(of: bar),
              children.indices.contains(slot) else { return nil }
        return children[slot]
    }

    static func readRawItem(_ element: AXUIElement, bundleID: String, appName: String, slot: Int) -> RawItem? {
        guard let role = value(element, kAXRoleAttribute) as? String, role == kAXMenuBarItemRole else { return nil }
        let title = value(element, kAXTitleAttribute) as? String ?? ""
        var ownerPID: pid_t = 0
        guard AXUIElementGetPid(element, &ownerPID) == .success else { return nil }
        return RawItem(bundleID: bundleID, appName: appName, slot: slot, title: title,
                       instanceID: "\(ownerPID):\(CFHash(element))", frame: frame(of: element))
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute),
              let dimensions = value(element, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    // MARK: Observing

    /// Calls `handler` (on a background thread) whenever one of `notifications` fires on the app's status items.
    /// Blocks; call on `queue`.
    @discardableResult
    func observeExtrasMenuBar(pid: pid_t, notifications: [String], handler: @escaping (String) -> Void) -> Bool {
        guard let bar = Self.extrasMenuBar(of: Self.application(pid)) else { return false }
        return observe(pid: pid, element: bar, notifications: notifications, handler: handler)
    }

    /// Calls `handler` (on a background thread) whenever one of `notifications` fires on `element`.
    /// Blocks; call on `queue`.
    @discardableResult
    func observe(pid: pid_t, element: AXUIElement, notifications: [String], handler: @escaping (String) -> Void) -> Bool {
        guard let observer = AXObserverBridgeCreate(pid, { _, notification in handler(notification as String) }) else { return false }
        var added = false
        for notification in notifications where AXObserverBridgeAddNotification(observer, element, notification) {
            added = true
        }
        guard added else { return false }
        CFRunLoopAddSource(observerRunLoop.getCFRunLoop(), AXObserverGetRunLoopSource(observer), CFRunLoopMode.defaultMode)
        observers.append(observer)
        return true
    }
}
