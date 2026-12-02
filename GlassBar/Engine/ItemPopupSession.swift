import AppKit
import GlassBarCore

/// One left click on a panel icon whose item has no menu. The item is pressed through Accessibility where it
/// is, hidden or not, and the window its app opens is brought under the icon and watched until it closes.
/// Neither the separator nor the pointer is touched. A hidden item's window opens beside the item, off screen,
/// so it is first seen where GlassBar puts it.
@MainActor
final class ItemPopupSession {
    private static let openTimeout: TimeInterval = 1.5
    private static let openPoll: UInt64 = 15_000_000
    private static let watchInterval: UInt64 = 200_000_000
    /// However long the window stays open, stop watching after this; the panel then closes and the window stays.
    private static let watchLimit: TimeInterval = 600
    /// An app that closes its window on the same outside click gets this long before the item is pressed again.
    private static let dismissGrace: UInt64 = 150_000_000
    private static let closeCheckDelay: UInt64 = 300_000_000
    /// How often the window is put back after its app moved it, before GlassBar gives up.
    private static let replacementLimit = 2

    private let item: BarItem
    private let pid: pid_t
    private let anchor: () -> PopupAnchor?
    private let completion: (ItemOpener.Outcome) -> Void
    private let client = AccessibilityClient.shared
    private let startedAt = Date()
    private var task: Task<Void, Never>?
    private var openedWindow: AXUIElement?
    private var lastFrame: CGRect?
    private var isDismissing = false
    /// Asked to close before the window appeared: it is closed as soon as it does.
    private var dismissesOnOpen = false
    private var isFinished = false

    /// - Parameter anchor: Where the icon is now; nil once the panel no longer shows it.
    init(item: BarItem, pid: pid_t, anchor: @escaping () -> PopupAnchor?, completion: @escaping (ItemOpener.Outcome) -> Void) {
        self.item = item
        self.pid = pid
        self.anchor = anchor
        self.completion = completion
    }

    func start() {
        task = Task { [self] in await run() }
    }

    /// Whether a click at this point, in top-left-origin screen coordinates, landed in the opened window.
    func contains(_ point: CGPoint) -> Bool {
        lastFrame?.contains(point) ?? false
    }

    /// Closes the window the way a second click on the item would. An app that closes it by itself on the same
    /// click gets a moment first, so that the press does not open it again.
    func dismiss() {
        guard !isFinished, !isDismissing else { return }
        guard let window = openedWindow else {
            dismissesOnOpen = true
            return
        }
        isDismissing = true
        Task { [self] in
            try? await Task.sleep(nanoseconds: Self.dismissGrace)
            guard !isFinished else { return }
            guard await client.frameIfShown(window, pid: pid) != nil else {
                finish(.dismissed, "closed by the app")
                return
            }
            let failure = await client.pressInPlace(item, apps: NSWorkspace.shared.runningApplications)
            trace("pressed again to close; failure=\(failure ?? "none")")
            try? await Task.sleep(nanoseconds: Self.closeCheckDelay)
            guard !isFinished else { return }
            let isStillShown = await client.frameIfShown(window, pid: pid) != nil
            finish(.dismissed, isStillShown ? "still open after the second press; left to the app" : "closed by the second press")
        }
    }

    /// Stops without reporting; whatever the app opened stays.
    func cancel() {
        isFinished = true
        task?.cancel()
    }

    private func run() async {
        let before = await client.windowsBeforePress(pid: pid)
        if let failure = await client.pressInPlace(item, apps: NSWorkspace.shared.runningApplications) {
            finish(.failed(.menuUnavailable(failure)), "press refused: \(failure)")
            return
        }
        trace("pressed state=\(item.positionState)")
        guard let opened = await waitForOpenedWindow(since: before) else {
            guard !Task.isCancelled else { return }
            finish(.failed(.popupDidNotOpen), "nothing opened within \(Self.openTimeout)s")
            return
        }
        lastFrame = opened.frame
        trace("opened by pid=\(pid) app=\(item.appName) kind=\(opened.kind) subrole=\(opened.subrole ?? "none") frame=\(opened.frame) movable=\(opened.isMovable)")
        if opened.kind == .main {
            // The window may have opened behind the app in front; bringing its app forward is what a click on the
            // menu bar does too.
            NSRunningApplication(processIdentifier: pid)?.activate()
            finish(.completed, "the app showed its main window; left where the app put it and brought to the front")
            return
        }
        guard let element = opened.element else {
            finish(.failed(.popupNotMovable), "the window is not described to Accessibility and cannot be moved")
            return
        }
        openedWindow = element
        if dismissesOnOpen {
            dismiss()
            return
        }
        guard opened.isMovable else {
            finish(.failed(.popupNotMovable), "the window cannot be moved")
            return
        }
        await place(element)
    }

    private func waitForOpenedWindow(since before: AccessibilityClient.WindowsBeforePress) async -> AccessibilityClient.OpenedWindow? {
        while Date().timeIntervalSince(startedAt) < Self.openTimeout, !Task.isCancelled {
            if let opened = await client.openedWindow(pid: pid, since: before) { return opened }
            try? await Task.sleep(nanoseconds: Self.openPoll)
        }
        return nil
    }

    /// Puts the window under the icon and keeps it there while it is open: apps may position their window again
    /// after showing it. One that keeps moving it away is left alone after a few tries.
    private func place(_ window: AXUIElement) async {
        var placedAt: CGPoint?
        var placements = 0
        while !Task.isCancelled, Date().timeIntervalSince(startedAt) < Self.watchLimit {
            guard let frame = await client.frameIfShown(window, pid: pid) else {
                finish(isDismissing ? .dismissed : .completed, "closed")
                return
            }
            lastFrame = frame
            let isWhereItWasPut = placedAt.map { PopupPlacement.isPlaced(frame, at: $0) } ?? false
            if !isWhereItWasPut, !isDismissing {
                guard placements <= Self.replacementLimit else {
                    finish(.failed(.popupMovedBack), "the app keeps moving the window to \(frame)")
                    return
                }
                guard let anchor = anchor() else {
                    finish(.failed(.menuUnavailable("面板已经关闭，打开的窗口没有移到图标下方。")), "the panel no longer shows the icon")
                    return
                }
                let origin = PopupPlacement.origin(for: frame.size, under: anchor)
                lastFrame = await client.moveWindow(window, to: origin)
                placements += 1
                placedAt = origin
                trace("placed try=\(placements) from=\(frame) to=\(origin) now=\(String(describing: lastFrame))")
            }
            try? await Task.sleep(nanoseconds: Self.watchInterval)
        }
        guard !Task.isCancelled else { return }
        finish(.completed, "stopped watching after \(Int(Self.watchLimit))s; the window stays")
    }

    private func finish(_ outcome: ItemOpener.Outcome, _ reason: String) {
        guard !isFinished else { return }
        isFinished = true
        task?.cancel()
        trace("finished: \(reason)")
        completion(outcome)
    }

    private func trace(_ message: String) {
        let elapsed = Int(Date().timeIntervalSince(startedAt) * 1000)
        Log.panel.info("popup \(item.bundleID)#\(item.id.slot) +\(elapsed)ms \(message)")
    }
}
