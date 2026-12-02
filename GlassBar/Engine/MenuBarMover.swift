import AppKit
import GlassBarCore

/// Moves one item to a place in a group with `CommandDragEvents`, the Command drag macOS itself offers for
/// rearranging the menu bar: across the separator, or within its group to reorder the menu bar. Nothing is ever opened: no
/// separator, no item comes into view. A move counts once the window list shows the item where it was asked to
/// be; one that does not get there fails and says so. The caller holds the input gate and the user input watch
/// for a whole series of moves.
@MainActor
final class MenuBarMover {
    enum Outcome {
        case placed
        /// The user's input ended the move; trying again later may work.
        case interrupted(String)
        /// The separator is right of the toggle. Nothing was sent; the order has to be repaired first.
        case controlsOutOfOrder
        /// The menu bar the move was for is not drawn any more, for instance because another display's is in use.
        case menuBarNotShown
        /// A full-screen app, or hiding the menu bar, has slid the menu bar away; nothing was sent.
        case menuBarSlidAway
        case failed(String)
    }

    /// What a series of moves shares.
    struct Context {
        let displayID: UInt32
        let input: UserInputWatch
    }

    private static let eventTries = 3
    /// Moves measured on a real Mac were in place within about 100 ms; this leaves room for a slower one.
    private static let eventConfirmationTimeout: TimeInterval = 0.4
    private static let confirmationInterval: UInt64 = 10_000_000
    private static let unidentifiedMessage = "无法确认源图标、分隔符或开关的身份与位置，未发送移动。"
    private static let notPlacedMessage = "没能移动这个图标，菜单栏保持原样。请稍后再试。"
    static let outOfOrderMessage = "分隔符与开关的实际顺序异常，未发送移动。"
    static let menuBarNotShownMessage = "目标屏的菜单栏没有显示，已停止移动。"
    static let menuBarSlidAwayMessage = "菜单栏被全屏应用或自动隐藏收起了。为避免图标被系统移除，此时不移动图标；请退出全屏或切换到有菜单栏的桌面后点「重试」。"
    /// How long the separator and toggle may take to come to rest after a move; a slide takes about a second.
    private static let restTimeoutForControls: TimeInterval = 1.5
    private static let restPoll: UInt64 = 10_000_000
    /// How long a move waits for the menu bar to let go of the previous drag before it starts its own.
    private static let dragReleaseTimeout: TimeInterval = 0.6
    private static let dragReleasePoll: UInt64 = 10_000_000
    private let client = AccessibilityClient.shared

    /// - Parameter inventory: The latest read. Window IDs outlive moves and separator changes, so it need not be
    ///   read again.
    func move(_ request: MoveRequest, inventory: Inventory, context: Context) async -> Outcome {
        let key = request.key
        let takeover = PointerTakeover(operation: "move \(key.bundleID)#\(key.slot) display=\(context.displayID) collapse=\(request.collapsed) attempt=\(request.attempt)",
                                       log: Log.engine, input: context.input)
        defer { takeover.releasePointer() }
        guard client.isTrusted else { return .failed("需要辅助功能权限。") }
        guard let item = inventory.items.first(where: { $0.id == key }), let windowID = item.windowID,
              let frame = item.frame, let controls = inventory.controls else {
            takeover.trace("not identified: \(inventory.items.first { $0.id == key }?.matchEvidence ?? "item not read")")
            return .failed(Self.unidentifiedMessage)
        }
        if request.placement.isStandard, controls.hasPlaced(frame, collapsed: request.collapsed) {
            takeover.trace("already placed source=\(frame)")
            return .placed
        }
        let attempt = Attempt(key: key, windowID: windowID, placement: request.placement, displayID: context.displayID,
                              inventory: inventory, controls: controls, takeover: takeover)
        switch await attempt.move() {
        case .placed: return .placed
        case .controlsOutOfOrder: return .controlsOutOfOrder
        case .menuBarNotShown: return .menuBarNotShown
        case .menuBarSlidAway: return .menuBarSlidAway
        case .notPlaced: return .failed(Self.notPlacedMessage)
        }
    }

    /// The separator's and toggle's windows read right now; nil when either is gone.
    static func liveControls(_ controls: ControlWindows) -> ControlWindows? {
        let windows = AccessibilityClient.statusWindows()
        guard let separator = windows.first(where: { $0.id == controls.separator.id }),
              let toggle = windows.first(where: { $0.id == controls.toggle.id }) else { return nil }
        return ControlWindows(toggle: toggle, separator: separator)
    }

    /// The separator's and toggle's windows once they have come to rest (`StillnessWatch`), or as they are when
    /// that takes too long; nil when either is gone. Only where a judgement must not rest on a passing frame:
    /// a normal move judges order from a single reading, which a slide cannot turn around.
    static func restingControls(_ controls: ControlWindows) async -> ControlWindows? {
        let deadline = Date().addingTimeInterval(restTimeoutForControls)
        var watch = StillnessWatch()
        while true {
            guard let current = liveControls(controls) else { return nil }
            let isStill = watch.sample([current.separator.frame, current.toggle.frame], at: ProcessInfo.processInfo.systemUptime)
            if isStill || Date() >= deadline { return current }
            try? await Task.sleep(nanoseconds: restPoll)
        }
    }

    /// Waits until none of the given status item windows on the toggle's row is held by a drag any more, so that a
    /// move never starts while the menu bar is still finishing the last one. Returns whether that happened in time.
    static func waitForDragsToEnd(onRowOf toggle: StatusWindow, among itemWindows: Set<UInt32>) async -> Bool {
        let deadline = Date().addingTimeInterval(dragReleaseTimeout)
        while true {
            let isHeld = AccessibilityClient.statusWindows().contains {
                itemWindows.contains($0.id) && DragHold.isHeld($0.frame, rowMinY: toggle.frame.minY, rowHeight: toggle.frame.height)
            }
            if !isHeld { return true }
            guard Date() < deadline else { return false }
            try? await Task.sleep(nanoseconds: dragReleasePoll)
        }
    }

    /// Puts the separator back left of the toggle, where everything assumes it is; a separator right of the
    /// toggle would push the toggle off screen once collapsed. The toggle is moved just right of the separator
    /// with the same events as any item, which opens nothing. Returns whether they are in order afterwards.
    /// - Parameter itemWindows: The windows of every status item, whose drags have to be over first.
    func restoreControlOrder(_ controls: ControlWindows, itemWindows: Set<UInt32>, context: Context) async -> Bool {
        let takeover = PointerTakeover(operation: "restore control order display=\(context.displayID)", log: Log.engine, input: context.input)
        defer { takeover.releasePointer() }
        let watched = itemWindows.union([controls.toggle.id, controls.separator.id])
        let rowState = MenuBarRowState(row: controls.toggle.frame, isDrawn: controls.toggle.isDrawn, display: CGDisplayBounds(context.displayID))
        guard rowState == .shown, await Self.waitForDragsToEnd(onRowOf: controls.toggle, among: watched) else {
            takeover.trace("not repaired: the menu bar is not drawn or a drag is still holding a window")
            return false
        }
        let route = DragRoute.show(controls.toggle.id, rightOf: controls.separator.frame)
        let hasFollowed = await CommandDragEvents.perform(route)
        let settled = await Self.restingControls(controls)
        takeover.trace("toggle moved right of the separator by events followed=\(hasFollowed) inOrder=\(settled?.areInOrder ?? false)")
        return settled?.areInOrder == true
    }

    /// One move of one item.
    private struct Attempt {
        enum Result {
            case placed, notPlaced, controlsOutOfOrder, menuBarNotShown, menuBarSlidAway
        }

        let key: ItemKey
        let windowID: UInt32
        let placement: MovePlacement
        let displayID: UInt32
        let inventory: Inventory
        let controls: ControlWindows
        let takeover: PointerTakeover

        private var collapsed: Bool { placement.collapsed }

        /// The listed items' windows as the window list shows them now, by item.
        @MainActor
        private func liveFrames() -> [ItemKey: CGRect] {
            let windows = Dictionary(AccessibilityClient.statusWindows().map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
            var frames: [ItemKey: CGRect] = [:]
            for item in inventory.items {
                guard let id = item.windowID, let frame = windows[id] else { continue }
                frames[item.id] = frame
            }
            return frames
        }

        /// Wherever the placement asks, which may be off screen among the hidden items. Each try starts only once
        /// the menu bar draws the toggle, has let go of any earlier drag and keeps the separator left of the toggle,
        /// and counts only if the separator stays so.
        @MainActor
        func move() async -> Result {
            let direction = collapsed ? "hide" : "show"
            let watched = Set(inventory.items.compactMap(\.windowID)).union([controls.toggle.id, controls.separator.id])
            for number in 1...MenuBarMover.eventTries {
                guard var start = MenuBarMover.liveControls(controls) else { return .notPlaced }
                switch MenuBarRowState(row: start.toggle.frame, isDrawn: start.toggle.isDrawn, display: CGDisplayBounds(displayID)) {
                case .shown:
                    break
                case .slidAway:
                    takeover.trace("\(direction) refused: the menu bar is slid away, row at \(start.toggle.frame)")
                    return .menuBarSlidAway
                case .notDrawn:
                    takeover.trace("\(direction) stopped: the menu bar with the toggle is not drawn")
                    return .menuBarNotShown
                }
                if !start.areInOrder {
                    // A single reading that says otherwise is checked once the two have come to rest.
                    guard let resting = await MenuBarMover.restingControls(controls), resting.areInOrder else { return .controlsOutOfOrder }
                    start = resting
                }
                guard await MenuBarMover.waitForDragsToEnd(onRowOf: start.toggle, among: watched) else {
                    takeover.trace("\(direction) not sent: an earlier drag is still holding a window")
                    return .notPlaced
                }
                let frames = liveFrames()
                guard let source = frames[key] else { return .notPlaced }
                if ItemOrder.reading(frames, controls: start).satisfies(placement, for: key) {
                    takeover.trace("\(direction): already in place before try=\(number)")
                    return .placed
                }
                guard let landingX = MoveLanding.x(for: placement, moving: key, frames: frames, controls: start) else { return .notPlaced }
                let row = collapsed ? start.separator.frame : start.toggle.frame
                let route = DragRoute.place(windowID, from: source, atX: landingX, row: row, screen: CGDisplayBounds(displayID))
                let startedAt = Date()
                let hasFollowed = await CommandDragEvents.perform(route)
                if !hasFollowed { _ = await MenuBarMover.restingControls(controls) }
                let isPlaced = (try? await confirmPlacement(timeout: MenuBarMover.eventConfirmationTimeout)) ?? false
                takeover.trace("\(direction) try=\(number) anchor=\(placement.anchor) followed=\(hasFollowed) placed=\(isPlaced) in \(Int(Date().timeIntervalSince(startedAt) * 1000))ms destination=\(route.destination)")
                if isPlaced { return .placed }
                if let reading = MenuBarMover.liveControls(controls), !reading.areInOrder,
                   let after = await MenuBarMover.restingControls(controls), !after.areInOrder {
                    takeover.trace("\(direction) left the separator right of the toggle: separator=\(after.separator.frame) toggle=\(after.toggle.frame)")
                    return .controlsOutOfOrder
                }
            }
            return .notPlaced
        }

        /// Window IDs outlive the move, so the result is read from the window list alone, as soon as the item
        /// shows where it was asked to be twice in a row with the separator still left of the toggle.
        @MainActor
        private func confirmPlacement(timeout: TimeInterval) async throws -> Bool {
            let startedAt = Date()
            var watch = PlacementWatch()
            while Date().timeIntervalSince(startedAt) < timeout {
                try await Task.sleep(nanoseconds: MenuBarMover.confirmationInterval)
                let windows = AccessibilityClient.statusWindows()
                guard let separator = windows.first(where: { $0.id == controls.separator.id }),
                      let toggle = windows.first(where: { $0.id == controls.toggle.id }) else {
                    _ = watch.sample(isPlaced: false)
                    continue
                }
                // A move that also moved the toggle or the separator out of order has not succeeded.
                let live = ControlWindows(toggle: toggle, separator: separator)
                let order = ItemOrder.reading(liveFrames(), controls: live)
                if watch.sample(isPlaced: live.areInOrder && order.satisfies(placement, for: key)) {
                    let source = windows.first { $0.id == windowID }?.frame
                    takeover.trace("confirmed after \(Int(Date().timeIntervalSince(startedAt) * 1000))ms source=\(String(describing: source)) separator=\(separator.frame) toggle=\(toggle.frame)")
                    return true
                }
            }
            takeover.trace("not confirmed within \(Int(timeout * 1000))ms")
            return false
        }
    }
}
