/// A request to put one item in one group, at one place in it.
public struct MoveRequest: Equatable, Sendable {
    public let key: ItemKey
    public let placement: MovePlacement
    /// Counts from one; a move the user interrupted is tried again with the next number.
    public let attempt: Int

    public var collapsed: Bool { placement.collapsed }

    public init(key: ItemKey, placement: MovePlacement, attempt: Int = 1) {
        self.key = key
        self.placement = placement
        self.attempt = attempt
    }

    /// To the group's standard place, as the eye button asks.
    public init(key: ItemKey, collapsed: Bool, attempt: Int = 1) {
        self.init(key: key, placement: .standard(collapsed: collapsed), attempt: attempt)
    }

    /// A further attempt follows one that already ran.
    public var hasStarted: Bool { attempt > 1 }
}

public enum MovePhase: Equatable, Sendable {
    case queued, moving
}

/// Where a requested move will leave an item, and whether it is running yet.
public struct PendingMove: Equatable, Sendable {
    public let placement: MovePlacement
    public let phase: MovePhase

    public var collapsed: Bool { placement.collapsed }

    public init(placement: MovePlacement, phase: MovePhase) {
        self.placement = placement
        self.phase = phase
    }

    public init(collapsed: Bool, phase: MovePhase) {
        self.init(placement: .standard(collapsed: collapsed), phase: phase)
    }
}

/// A move that ended without putting the item where it was asked to be.
public struct MoveFailure: Equatable, Sendable {
    public let reason: String
    /// Where the failed move was headed; trying again asks for the same place.
    public let placement: MovePlacement

    public var collapsed: Bool { placement.collapsed }

    public init(reason: String, placement: MovePlacement) {
        self.reason = reason
        self.placement = placement
    }

    public init(reason: String, collapsed: Bool) {
        self.init(reason: reason, placement: .standard(collapsed: collapsed))
    }
}

/// What the moves under way amount to, for the bar in settings that follows them.
public struct MoveProgress: Equatable, Sendable {
    /// The move running now, or the next one while none runs.
    public let current: MoveRequest
    /// False while the current move waits to run.
    public let isRunning: Bool
    /// The moves waiting behind the current one.
    public let queuedBehind: Int
    /// The moves that cancelling would withdraw: those that have never started.
    public let cancellableCount: Int

    public init(current: MoveRequest, isRunning: Bool, queuedBehind: Int, cancellableCount: Int) {
        self.current = current
        self.isRunning = isRunning
        self.queuedBehind = queuedBehind
        self.cancellableCount = cancellableCount
    }

    /// One line saying which item is on its way where, and how many wait behind it.
    public func summary(appName: String, destination: String) -> String {
        let verb = isRunning || current.hasStarted ? "正在移动" : "等待移动"
        let sentence = "\(verb)「\(appName)」→ \(destination)"
        guard queuedBehind > 0 else { return sentence }
        return "\(sentence) · 还有 \(queuedBehind) 个排队"
    }
}

/// The moves the user asked for, carried out one at a time in the order they were asked for.
public struct MoveQueue: Sendable {
    /// A move the user interrupted is tried once more; interrupting that one too ends it.
    public static let attemptLimit = 2

    public private(set) var running: MoveRequest?
    private var waiting: [MoveRequest] = []

    public var hasWaiting: Bool { !waiting.isEmpty }
    public var isIdle: Bool { running == nil && waiting.isEmpty }

    public init() {}

    /// Asks for an item to end up collapsed or not, at the group's standard place.
    /// - Parameter isCollapsedNow: Where the item is, or nil when that is unknown.
    public mutating func request(_ key: ItemKey, collapsed: Bool, isCollapsedNow: Bool?) {
        request(key, placement: .standard(collapsed: collapsed), isCollapsedNow: isCollapsedNow)
    }

    /// Asks for an item to end up at a place. A waiting request for the same item is replaced and keeps its place
    /// in the queue. Asking for the standard place of the group the item will be in anyway withdraws it; a
    /// particular place is always kept, the move finding out whether the item is there already.
    /// - Parameter isCollapsedNow: Where the item is, or nil when that is unknown.
    public mutating func request(_ key: ItemKey, placement: MovePlacement, isCollapsedNow: Bool?) {
        let runningForItem = running?.key == key ? running : nil
        let placeWithoutWaitingRequest = runningForItem?.collapsed ?? isCollapsedNow
        let waitingIndex = waiting.firstIndex { $0.key == key }
        if placement.isStandard, placeWithoutWaitingRequest == placement.collapsed {
            if let waitingIndex { waiting.remove(at: waitingIndex) }
            return
        }
        let request = MoveRequest(key: key, placement: placement)
        if let waitingIndex {
            waiting[waitingIndex] = request
        } else {
            waiting.append(request)
        }
    }

    /// Takes the next request; nil while one is running or none waits.
    public mutating func startNext() -> MoveRequest? {
        guard running == nil, !waiting.isEmpty else { return nil }
        let next = waiting.removeFirst()
        running = next
        return next
    }

    /// Ends the running move. One the user interrupted goes back to the front, unless it has used its attempts
    /// or the user has since asked for something else for that item. Returns whether it was put back.
    @discardableResult
    public mutating func finishRunning(interrupted: Bool) -> Bool {
        guard let finished = running else { return false }
        running = nil
        let hasNewerRequest = waiting.contains { $0.key == finished.key }
        guard interrupted, finished.attempt < Self.attemptLimit, !hasNewerRequest else { return false }
        waiting.insert(MoveRequest(key: finished.key, placement: finished.placement, attempt: finished.attempt + 1), at: 0)
        return true
    }

    /// Drops every waiting request. The running one ends through `finishRunning`.
    public mutating func removeWaiting() {
        waiting.removeAll()
    }

    /// Withdraws the requests that never started. A move the user's input interrupted keeps its further attempt,
    /// so that the very click that asks for this does not drop the move it interrupted.
    public mutating func removeNeverStarted() {
        waiting.removeAll { !$0.hasStarted }
    }

    /// nil while nothing runs or waits.
    public var progress: MoveProgress? {
        guard let current = running ?? waiting.first else { return nil }
        let isRunning = running != nil
        return MoveProgress(current: current, isRunning: isRunning,
                            queuedBehind: isRunning ? waiting.count : waiting.count - 1,
                            cancellableCount: waiting.filter { !$0.hasStarted }.count)
    }

    /// The direction the item is headed in; a waiting request wins over a running one, since it runs later.
    public func pendingMove(for key: ItemKey) -> PendingMove? {
        if let queued = waiting.last(where: { $0.key == key }) {
            return PendingMove(placement: queued.placement, phase: .queued)
        }
        guard let running, running.key == key else { return nil }
        return PendingMove(placement: running.placement, phase: .moving)
    }

    /// Every request not yet finished, in the order they will have run: the running one first.
    public var pendingRequests: [MoveRequest] {
        (running.map { [$0] } ?? []) + waiting
    }
}
