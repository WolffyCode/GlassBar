import AppKit
import GlassBarCore

/// One synthetic operation's use of the pointer, shared by moves and clicks. It waits for the user to let
/// go, brings the menu bar into view when needed, aborts on user input and puts the pointer back.
/// Every step is traced with the time since the operation began.
@MainActor
final class PointerTakeover {
    private static let releaseTimeout: TimeInterval = 5
    private static let revealTimeout: TimeInterval = 3
    private static let pollInterval: UInt64 = 30_000_000

    let input: UserInputWatch
    private let operation: String
    private let log: Log.Channel
    private let startedAt = Date()
    /// Where the pointer was before GlassBar first moved it; nil while it has not, or once it is back.
    private var pointerBeforeMoving: CGPoint?
    /// Where GlassBar last put the pointer.
    private var pointerPutAt: CGPoint?

    /// - Parameter input: Watches the user. A series of moves shares one, so that rest carries over between them.
    init(operation: String, log: Log.Channel, input: UserInputWatch) {
        self.operation = operation
        self.log = log
        self.input = input
    }

    func trace(_ message: String) {
        log.info("\(operation) +\(Self.milliseconds(since: startedAt))ms \(message)")
    }

    func traceFailure(_ error: Error) {
        trace("failed: \(error); aborting input: \(input.interruption.abortingEvent ?? "none")")
    }

    /// Starts a borrowed click: from here on a key or button press ends it; pointer motion does not.
    func startWatching() throws {
        guard input.start(stage: .borrowing) else { throw PointerTakeoverFailure.monitorUnavailable }
        trace("started")
    }

    func checkNotInterrupted() throws {
        try Task.checkCancellation()
        guard input.isActive else { throw PointerTakeoverFailure.monitorUnavailable }
        guard !input.interrupted else { throw PointerTakeoverFailure.userInput }
    }

    /// Waits until the user holds no button or modifier key, which would turn a click into something else.
    /// The hand may keep moving: a click lands where it is posted.
    func waitForRelease() async throws {
        try await wait(for: "release", timeout: Self.releaseTimeout) { !isHoldingAnything }
    }

    /// Hands the pointer back after a move in a series; the shared watch keeps running for the next one.
    func releasePointer() {
        restorePointer()
        input.beginNextOperation()
    }

    /// Remembers where the pointer was, ahead of GlassBar putting it somewhere else.
    func willMovePointer(to point: CGPoint) {
        if pointerBeforeMoving == nil {
            pointerBeforeMoving = Pointer.location
        }
        pointerPutAt = point
    }

    /// Returns once the windows are drawn and have stopped moving. An auto-hidden or full-screen menu bar that
    /// is not showing is summoned by pushing the pointer against the top edge of its display.
    /// The first window decides where along the edge the pointer goes.
    func revealMenuBar(on displayID: UInt32, requiring windowIDs: [UInt32]) async throws -> MenuBarGeometry {
        let waitingSince = Date()
        var previousFrames: [CGRect]?
        var isShowing = false
        var didSummon = false
        while Date().timeIntervalSince(waitingSince) < Self.revealTimeout {
            try checkNotInterrupted()
            let geometry = AccessibilityClient.menuBarGeometry(displayID: displayID)
            isShowing = geometry?.isMenuBarVisible ?? false
            let frames = geometry?.drawnWindows(windowIDs)?.map(\.frame)
            // Items may still be sliding into place, so coordinates are taken only once two samples agree.
            if let geometry, let frames, frames == previousFrames {
                trace("menu bar ready after \(Self.milliseconds(since: waitingSince))ms summoned=\(didSummon) frames=\(frames)")
                return geometry
            }
            previousFrames = frames
            if !isShowing {
                let targetFrame = geometry?.windows.first { $0.id == windowIDs.first }?.frame
                try summonMenuBar(on: displayID, near: targetFrame?.midX)
                didSummon = true
            }
            try await Task.sleep(nanoseconds: Self.pollInterval)
        }
        trace("menu bar not ready after \(Self.milliseconds(since: waitingSince))ms showing=\(isShowing) summoned=\(didSummon) windows=\(windowIDs)")
        throw isShowing ? PointerTakeoverFailure.targetNotDrawn : PointerTakeoverFailure.menuBarDidNotAppear
    }

    /// Ends the abort rule: the user may use the pointer and keyboard again.
    func stopWatching() {
        input.stop()
    }

    /// Puts the pointer back where it was, unless the user has taken it elsewhere in the meantime.
    func restorePointer() {
        guard let original = pointerBeforeMoving, let putAt = pointerPutAt else { return }
        pointerBeforeMoving = nil
        let hasUserTakenIt = input.interruption.stage == .owning
            ? input.interruption.didUserMovePointer
            : !Pointer.isNear(Pointer.location, putAt)
        guard !hasUserTakenIt else {
            trace("pointer stays where the user moved it")
            return
        }
        Pointer.move(to: original)
        trace("pointer restored to \(original)")
    }

    private func wait(for condition: String, timeout: TimeInterval, until isMet: () -> Bool) async throws {
        let waitingSince = Date()
        while true {
            try checkNotInterrupted()
            if isMet() { break }
            guard Date().timeIntervalSince(waitingSince) < timeout else {
                throw PointerTakeoverFailure.pointerNeverRested
            }
            try await Task.sleep(nanoseconds: Self.pollInterval)
        }
        trace("\(condition) after \(Self.milliseconds(since: waitingSince))ms pointer=\(Pointer.location)")
    }

    private func summonMenuBar(on displayID: UInt32, near targetX: CGFloat?) throws {
        let display = CGDisplayBounds(displayID)
        let isOnDisplay = targetX.map { $0 >= display.minX && $0 < display.maxX } ?? false
        let edge = CGPoint(x: isOnDisplay ? targetX ?? display.midX : display.midX, y: display.minY)
        willMovePointer(to: edge)
        try Pointer.push(againstTopEdgeAt: edge)
    }

    private var isHoldingAnything: Bool {
        let isHoldingButton = NSEvent.pressedMouseButtons != 0
        let isHoldingModifier = !NSEvent.modifierFlags.isDisjoint(with: UserInputWatch.modifierKeys)
        return isHoldingButton || isHoldingModifier
    }

    private static func milliseconds(since start: Date) -> Int {
        Int(Date().timeIntervalSince(start) * 1000)
    }
}
