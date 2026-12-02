import AppKit

/// Puts the pointer back after GlassBar's own events have moved it: the session stream moves the pointer to where
/// an event is posted some time after it is posted, which would undo a restore made at once. So the pointer goes
/// back once it has reached that place, or, for a place off screen, once it has stopped at the screen's edge;
/// and again only if a late event takes it back there. Anywhere else the user has moved it, and it stays with them.
@MainActor
enum PointerReturn {
    private static let checkPoll: UInt64 = 5_000_000
    /// The session stream may take this long to move the pointer to the event.
    private static let arrivalChecks = 20
    /// Put back, the pointer has to stay put for this many checks in a row.
    private static let stableChecks = 3
    private static let restoreChecks = 30
    private static let tolerance: CGFloat = 1

    /// - Parameter release: Where GlassBar's last event was posted.
    static func restore(to point: CGPoint, after release: CGPoint) async {
        // An off-screen release leaves the pointer at the screen's edge instead, so arriving there counts too:
        // the pointer has left where it was and stopped.
        var previous = CGEvent(source: nil)?.location ?? point
        for _ in 0..<arrivalChecks {
            if isPointer(near: release) { break }
            try? await Task.sleep(nanoseconds: checkPoll)
            let current = CGEvent(source: nil)?.location ?? previous
            let hasStoppedAway = !isPointer(near: point) && abs(current.x - previous.x) <= tolerance
                && abs(current.y - previous.y) <= tolerance
            if hasStoppedAway { break }
            previous = current
        }
        let releaseArrival = CGEvent(source: nil)?.location ?? release
        CGWarpMouseCursorPosition(point)
        var stableChecks = 0
        for _ in 0..<restoreChecks where stableChecks < Self.stableChecks {
            try? await Task.sleep(nanoseconds: checkPoll)
            if isPointer(near: point) {
                stableChecks += 1
            } else if isPointer(near: release) || isPointer(near: releaseArrival) {
                stableChecks = 0
                CGWarpMouseCursorPosition(point)
            } else {
                Log.engine.info("the user moved the pointer meanwhile; it stays where they put it")
                return
            }
        }
    }

    private static func isPointer(near point: CGPoint) -> Bool {
        let now = CGEvent(source: nil)?.location ?? point
        return abs(now.x - point.x) <= tolerance && abs(now.y - point.y) <= tolerance
    }
}
