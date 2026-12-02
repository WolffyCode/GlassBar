import AppKit
import GlassBarCore

/// Clicks one status item in the menu bar, for a menu that is empty until it opens, when the user asks for the
/// original menu. Brings the item and its menu bar into view, clicks it with a real
/// pointer event, gives the pointer straight back, and waits for what opened to close. One instance per press.
@MainActor
final class ItemPressSession {
    /// Apps may place their window at the pointer, so it stays on the item until something opens, but no longer.
    private static let pointerHoldLimit: TimeInterval = 0.25
    private static let pointerHoldPoll: UInt64 = 20_000_000
    private static let pollInterval: TimeInterval = 0.2
    /// However long the menu stays open, stop watching after this and hide the item again.
    private static let watchLimit: TimeInterval = 120

    private let displayID: UInt32
    private let button: ItemMouseButton
    private let lease: Int
    private let item: BarItem
    private let pid: pid_t
    private let engine: SeparatorEngine
    private let client = AccessibilityClient.shared
    private let takeover: PointerTakeover
    private let onFinished: (ItemPressFailure?) -> Void
    private static var active: ItemPressSession?
    private var clickTask: Task<Void, Never>?
    private var finished = false
    private var watchTimer: Timer?
    private var watch = MenuWatchState()
    private var clickStarted = Date()
    /// The app's floating windows that existed before the click, so they are not mistaken for its menu.
    private var windowsBeforeClick: Set<CGWindowID> = []

    static func begin(item: BarItem, button: ItemMouseButton, displayID: UInt32, engine: SeparatorEngine, onFinished: @escaping (ItemPressFailure?) -> Void) {
        guard active == nil else {
            Log.panel.error("another item press is still active")
            onFinished(.busy)
            return
        }
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == item.bundleID }) else {
            Log.panel.error("cannot press \(item.bundleID)#\(item.id.slot): its app is no longer running")
            onFinished(.disappeared)
            return
        }
        guard let lease = InputOperations.gate.acquire() else { onFinished(.busy); return }
        let session = ItemPressSession(lease: lease, item: item, button: button, displayID: displayID, pid: app.processIdentifier, engine: engine, onFinished: onFinished)
        active = session
        session.start()
    }

    static func cancelActive() {
        guard let session = active else { return }
        if let task = session.clickTask {
            task.cancel()
        } else {
            session.finish()
        }
    }

    private init(lease: Int, item: BarItem, button: ItemMouseButton, displayID: UInt32, pid: pid_t, engine: SeparatorEngine, onFinished: @escaping (ItemPressFailure?) -> Void) {
        self.lease = lease
        self.displayID = displayID
        self.button = button
        self.item = item
        self.pid = pid
        self.engine = engine
        self.onFinished = onFinished
        takeover = PointerTakeover(operation: "press \(item.bundleID)#\(item.id.slot) display=\(displayID) button=\(button.rawValue)", log: Log.panel, input: UserInputWatch())
    }

    private func start() {
        clickTask = Task { [self] in
            do {
                try await click()
                clickTask = nil
                startWatching()
            } catch is CancellationError {
                clickTask = nil
                finish()
            } catch {
                clickTask = nil
                takeover.traceFailure(error)
                finish(Self.failure(for: error))
            }
        }
    }

    /// Clicks the item the way a person would.
    private func click() async throws {
        guard let windowID = item.windowID else { throw ItemPressFailure.identityUnconfirmed }
        try takeover.startWatching()
        let plan = PressPlanner.plan(for: item)
        takeover.trace("plan=\(plan) state=\(item.positionState)")
        if plan == .revealEverythingThenFind {
            engine.reveal(length: 0)
        }
        try await takeover.waitForRelease()
        _ = try await takeover.revealMenuBar(on: displayID, requiring: [windowID])
        let refreshed = await client.refreshedItem(item, pid: pid, controls: engine.controlItems, displayID: displayID)
        try takeover.checkNotInterrupted()
        guard let refreshed else { throw ItemPressFailure.disappeared }
        guard refreshed.windowID != nil else { throw ItemPressFailure.identityUnconfirmed }
        guard refreshed.positionState == .onScreen else { throw ItemPressFailure.insufficientSpace }
        guard let frame = refreshed.frame, frame.width > 0 else { throw ItemPressFailure.invalidPosition }

        // The frame is the item's window in top-left-origin coordinates; it fills the top of the menu bar.
        let point = CGPoint(x: frame.midX, y: frame.midY)
        // The window list is the last word on what a click at this point lands on.
        let windowsAtPoint = AccessibilityClient.statusWindows().filter { $0.isDrawn && $0.frame.contains(point) }.map(\.id)
        takeover.trace("click window=\(windowID) frame=\(frame) point=\(point) drawnWindowsAtPoint=\(windowsAtPoint)")
        guard windowsAtPoint.contains(windowID) else { throw ItemPressFailure.identityUnconfirmed }
        windowsBeforeClick = Self.floatingWindows(pid: pid)
        takeover.willMovePointer(to: point)
        let didClick = try await Pointer.click(at: point, button: button, checkBeforeDown: takeover.checkNotInterrupted)
        guard didClick else { throw ItemPressFailure.busy }
        // The menu is the user's to work with from here on.
        takeover.stopWatching()
        takeover.trace("click sent")
        clickStarted = Date()
        try await waitForItemResponse()
        takeover.restorePointer()
    }

    private func waitForItemResponse() async throws {
        while Date().timeIntervalSince(clickStarted) < Self.pointerHoldLimit, !hasOpenedWindow {
            try await Task.sleep(nanoseconds: Self.pointerHoldPoll)
        }
    }

    /// Whether the app has shown a menu or popover since the click.
    private var hasOpenedWindow: Bool {
        Self.floatingWindows(pid: pid).contains { !windowsBeforeClick.contains($0) }
    }

    private static func failure(for error: Error) -> ItemPressFailure {
        if let failure = error as? ItemPressFailure { return failure }
        if let failure = error as? PointerTakeoverFailure { return .takeover(failure) }
        return .clickFailed
    }

    private func startWatching() {
        // The timer keeps the session alive while the menu is open; `finish` invalidates it.
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [self] _ in poll() }
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
        poll()
    }

    private func poll() {
        let elapsed = Date().timeIntervalSince(clickStarted)
        let previouslySawMenu = watch.sawMenu
        let done = watch.poll(menuWindowPresent: hasOpenedWindow, elapsed: elapsed)
        if !previouslySawMenu, watch.sawMenu { takeover.trace("menu detected pid=\(pid)") }
        guard done || elapsed > Self.watchLimit else { return }
        watchTimer?.invalidate()
        watchTimer = nil
        if watch.sawMenu {
            takeover.trace("menu closed after \(String(format: "%.1f", elapsed)) s")
        } else {
            takeover.trace("no menu appeared")
        }
        finish(watch.sawMenu ? nil : .menuDidNotOpen)
    }

    /// The app's windows that float above ordinary windows: menus and popovers live here.
    private static func floatingWindows(pid: pid_t) -> Set<CGWindowID> {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var result: Set<CGWindowID> = []
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  let layer = window[kCGWindowLayer as String] as? Int, layer >= 3,
                  let number = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            result.insert(number)
        }
        return result
    }

    private func finish(_ failure: ItemPressFailure? = nil) {
        guard !finished else { return }
        takeover.trace("finished menuSeen=\(watch.sawMenu) failure=\(String(describing: failure))")
        finished = true
        watchTimer?.invalidate()
        watchTimer = nil
        takeover.stopWatching()
        // A press that failed before or during the click still holds the pointer.
        takeover.restorePointer()
        InputOperations.gate.release(lease)
        if Self.active === self { Self.active = nil }
        onFinished(failure)
    }
}
