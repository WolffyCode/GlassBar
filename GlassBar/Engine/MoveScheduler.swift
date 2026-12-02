import AppKit
import GlassBarCore

/// Carries out the moves the user asks for in settings, one after another. A series of moves holds the input
/// gate and one user input watch throughout, and keeps the separator open between them, so that the menu bar
/// opens and closes once per series rather than once per item.
@MainActor
final class MoveScheduler {
    /// How often a series waiting for an item click to finish checks again.
    private static let gatePollInterval: UInt64 = 100_000_000
    /// A control order that could not be put right is not tried again for this long.
    private static let orderRepairPause: TimeInterval = 10

    /// Called whenever a request is added, starts or ends.
    var onChange: (() -> Void)?
    /// Called after each move, to read the menu bar again.
    var onMoveFinished: (() -> Void)?
    var currentInventory: () -> Inventory = { Inventory(items: [], timestamp: .distantPast) }
    var currentDisplayID: () -> UInt32 = { CGMainDisplayID() }
    /// False once GlassBar stops running, when the separator must stay open.
    var canCollapse: () -> Bool = { false }

    private let engine: SeparatorEngine
    private let mover = MenuBarMover()
    private var queue = MoveQueue()
    private var failures: [ItemKey: MoveFailure] = [:]
    /// Where confirmed moves left their items. The menu bar is opened up during a series, so these stand in for
    /// the layout until the first read after the series.
    private var confirmedMoves: [MoveRequest] = []
    private var task: Task<Void, Never>?
    private var isOrderRepairWanted = false
    private var lastOrderRepair = Date.distantPast

    init(engine: SeparatorEngine) {
        self.engine = engine
    }

    /// - Parameter isCollapsedNow: Where the item is, or nil when that is unknown.
    /// Asks for the item to end up at a place. A request for an item whose earlier one still waits replaces it.
    /// - Parameter isCollapsedNow: Where the item is, or nil when that is unknown.
    func request(_ key: ItemKey, placement: MovePlacement, isCollapsedNow: Bool?) {
        failures[key] = nil
        queue.request(key, placement: placement, isCollapsedNow: isCollapsedNow)
        onChange?()
        startIfIdle()
    }

    /// The order the groups will have once every move confirmed in this series and every one still under way or
    /// waiting has been made, starting from the last settled read. A move that fails drops out of it again.
    func expectedOrder(from settled: ItemOrder) -> ItemOrder {
        (confirmedMoves + queue.pendingRequests).reduce(settled) { order, move in order.applying(move.placement, to: move.key) }
    }

    /// Drops what has not started and stops the running move; its pointer and buttons are released as it ends.
    func cancelAll() {
        queue.removeWaiting()
        task?.cancel()
        onChange?()
    }

    /// Withdraws the moves still waiting to start; the one under way goes on.
    func cancelQueued() {
        queue.removeNeverStarted()
        onChange?()
    }

    var progress: MoveProgress? {
        queue.progress
    }

    func clearFailures() {
        failures.removeAll()
        onChange?()
    }

    func pendingMove(for key: ItemKey) -> PendingMove? {
        queue.pendingMove(for: key)
    }

    func failure(for key: ItemKey) -> MoveFailure? {
        failures[key]
    }

    /// Drops what earlier moves said about items no longer listed, so that an item that comes back starts clean.
    func forgetFailures(exceptFor listed: Set<ItemKey>) {
        let stale = failures.keys.filter { !listed.contains($0) }
        guard !stale.isEmpty else { return }
        stale.forEach { failures[$0] = nil }
        onChange?()
    }

    /// Whether a confirmed move left the item collapsed; nil when no move has confirmed it since the last read.
    func confirmedPlacement(for key: ItemKey) -> Bool? {
        confirmedMoves.last { $0.key == key }?.collapsed
    }

    /// Called with a read of the settled menu bar, which knows better than the moves did.
    func forgetConfirmedPlacements() {
        confirmedMoves.removeAll()
    }

    /// Puts the separator back left of the toggle, before any move waiting and after each series. Asked for on
    /// launch and whenever a read finds them the wrong way round.
    func repairControlOrder() {
        guard Date().timeIntervalSince(lastOrderRepair) >= Self.orderRepairPause else { return }
        isOrderRepairWanted = true
        startIfIdle()
    }

    private func startIfIdle() {
        guard task == nil, queue.hasWaiting || isOrderRepairWanted else { return }
        task = Task { [weak self] in
            await self?.runSeries()
            self?.task = nil
            // Requests made while a cancelled series wound down start a new one.
            self?.startIfIdle()
        }
    }

    private func runSeries() async {
        guard let lease = await acquireGate() else { return }
        let input = UserInputWatch()
        let displayID = currentDisplayID()
        guard input.start(stage: .waiting) else {
            failWaiting(PointerTakeoverFailure.monitorUnavailable.description)
            InputOperations.gate.release(lease)
            return
        }
        let context = MenuBarMover.Context(displayID: displayID, input: input)
        Log.engine.info("move series started display=\(displayID)")
        await repairControlOrderIfNeeded(context)
        while !Task.isCancelled, let request = queue.startNext() {
            onChange?()
            let outcome = await mover.move(request, inventory: currentInventory(), context: context)
            if case .controlsOutOfOrder = outcome {
                // Repaired before anything else moves, then the same request is tried once more.
                lastOrderRepair = .distantPast
                await repairControlOrderIfNeeded(context)
            }
            record(outcome, of: request)
            // Every other move would meet the same menu bar; they stop here, each keeping its place for 重试.
            switch outcome {
            case .menuBarNotShown: failWaiting(MenuBarMover.menuBarNotShownMessage)
            case .menuBarSlidAway: failWaiting(MenuBarMover.menuBarSlidAwayMessage)
            default: break
            }
            onMoveFinished?()
            onChange?()
        }
        await repairControlOrderIfNeeded(context)
        input.stop()
        concealSeparator()
        InputOperations.gate.release(lease)
        Log.engine.info("move series ended display=\(displayID)")
        onMoveFinished?()
        onChange?()
    }

    /// Checks the live window list, and once more after the two have come to rest, so that frames caught in the
    /// middle of a move never set off a repair.
    private func repairControlOrderIfNeeded(_ context: MenuBarMover.Context) async {
        isOrderRepairWanted = false
        let inventory = currentInventory()
        guard !Task.isCancelled, let controls = inventory.controls,
              let reading = MenuBarMover.liveControls(controls), !reading.areInOrder,
              let live = await MenuBarMover.restingControls(controls), !live.areInOrder else { return }
        lastOrderRepair = Date()
        Log.engine.error("separator found right of the toggle: separator=\(live.separator.frame) toggle=\(live.toggle.frame)")
        let isRepaired = await mover.restoreControlOrder(live, itemWindows: Set(inventory.items.compactMap(\.windowID)), context: context)
        Log.engine.info("control order repaired=\(isRepaired)")
    }

    /// Closes the separator, or leaves it open once GlassBar has stopped running.
    private func concealSeparator() {
        if canCollapse() { engine.collapse() } else { engine.reveal(length: 0) }
    }

    /// An item click may hold the gate while its menu is open; queued moves wait for it instead of failing.
    private func acquireGate() async -> Int? {
        while !Task.isCancelled {
            if let lease = InputOperations.gate.acquire() { return lease }
            try? await Task.sleep(nanoseconds: Self.gatePollInterval)
        }
        return nil
    }

    private func record(_ outcome: MenuBarMover.Outcome, of request: MoveRequest) {
        let key = request.key
        let failure = { (reason: String) in MoveFailure(reason: reason, placement: request.placement) }
        switch outcome {
        case .placed:
            queue.finishRunning(interrupted: false)
            failures[key] = nil
            confirmedMoves.append(request)
        case .interrupted(let reason):
            let willRetry = queue.finishRunning(interrupted: true)
            if !willRetry { failures[key] = failure(reason) }
        case .controlsOutOfOrder:
            let willRetry = queue.finishRunning(interrupted: true)
            if !willRetry { failures[key] = failure(MenuBarMover.outOfOrderMessage) }
        case .menuBarNotShown:
            queue.finishRunning(interrupted: false)
            failures[key] = failure(MenuBarMover.menuBarNotShownMessage)
        case .menuBarSlidAway:
            queue.finishRunning(interrupted: false)
            failures[key] = failure(MenuBarMover.menuBarSlidAwayMessage)
        case .failed(let reason):
            queue.finishRunning(interrupted: false)
            failures[key] = failure(reason)
        }
        Log.engine.info("move finished item=\(key.bundleID)#\(key.slot) collapsed=\(request.collapsed) attempt=\(request.attempt) outcome=\(outcome)")
    }

    private func failWaiting(_ reason: String) {
        while let request = queue.startNext() {
            queue.finishRunning(interrupted: false)
            failures[request.key] = MoveFailure(reason: reason, placement: request.placement)
        }
        onChange?()
    }
}
