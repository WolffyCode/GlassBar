import AppKit
import GlassBarCore

/// Moves a status item with the Command drag macOS offers for rearranging the menu bar, made of events: a
/// Command press far right on the menu bar's height, a Command drag to the destination and, once the item's
/// window has followed the drag there, a Command release at the destination. Every event names the moved
/// item's window in the raw window field 0x33 and nothing else; the system fills in the window under the
/// pointer itself. The press and the drag go into the session stream and to GlassBar's own process; the
/// release also to Control Center, which owns the status item windows. Neither the separator nor any other
/// item has to be on screen, and the destination may be off screen. Shared by the mover and the soak test.
///
/// A Command drag let go outside the menu bar removes the item from it. So every release is inside the bar's
/// height, and a drag whose window has not followed is let go at the item's own place instead, with the
/// pointer there: a drag the menu bar picks up late follows the pointer, and drops the item where it was. After
/// such a drag the pointer goes back only once the menu bar holds no item any more.
@MainActor
enum CommandDragEvents {
    /// Far right of every screen, a little below the top of the menu bar row.
    private static let pressX: CGFloat = 16000
    private static let pressDepth: CGFloat = 7
    /// The item's window follows the drag in about 75 ms on a real Mac.
    private static let followTimeout: TimeInterval = 0.25
    private static let followPoll: UInt64 = 2_000_000
    private static let followTolerance: CGFloat = 2
    /// How long the menu bar may take to let go of an item after the release, before it is let go once more.
    private static let releaseTimeout: TimeInterval = 0.5
    private static let releaseAttempts = 3
    private static let releasePoll: UInt64 = 5_000_000

    /// Posts the move. Returns whether the item's window followed the drag; the release is posted whatever
    /// happens, and the pointer, hidden throughout, is put back where it was.
    static func perform(_ route: DragRoute) async -> Bool {
        guard route.letsGoOnlyInsideTheBar else {
            Log.engine.error("refused a drag that could let go of window \(route.item) outside the menu bar: \(route)")
            return false
        }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let marker = CGEvent(source: source),
              let press = event(.leftMouseDown, at: CGPoint(x: pressX, y: route.row.minY + pressDepth), route: route, source: source),
              let drag = event(.leftMouseDragged, at: route.destination, route: route, source: source),
              let release = event(.leftMouseUp, at: route.release, route: route, source: source) else { return false }
        marker.type = .null
        marker.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let controlCenter = InputOperations.statusWindowOwner()
        let pointer = CGEvent(source: nil)?.location ?? .zero

        CursorConcealment.hide()
        defer { CursorConcealment.show() }
        if route.warpsFirst { CGWarpMouseCursorPosition(route.destination) }
        marker.post(tap: .cgSessionEventTap)
        for event in [press, drag] {
            event.post(tap: .cgSessionEventTap)
            event.postToPid(ownProcess)
        }
        let hasFollowed = await waitForWindow(route.item, at: route.destination)
        let releasePoint = hasFollowed ? route.release : route.cancel
        if !hasFollowed { CGWarpMouseCursorPosition(route.cancel) }
        release.location = releasePoint
        for attempt in 1...releaseAttempts {
            release.post(tap: .cgSessionEventTap)
            release.postToPid(ownProcess)
            if let controlCenter { release.postToPid(controlCenter) }
            // A drag the window followed ends with this release. Only one the menu bar has not picked up may start
            // late and follow the pointer, so only then does the pointer stay until the menu bar has let go.
            if hasFollowed { break }
            if await waitForRelease(of: route) { break }
            Log.engine.error("the menu bar still holds window \(route.item) after release \(attempt); letting go again at \(route.cancel)")
            CGWarpMouseCursorPosition(route.cancel)
            release.location = route.cancel
        }
        await PointerReturn.restore(to: pointer, after: releasePoint)
        return hasFollowed
    }

    /// Whether the menu bar has let go of the item: its window sits at the top of its row again.
    private static func waitForRelease(of route: DragRoute) async -> Bool {
        let deadline = Date().addingTimeInterval(releaseTimeout)
        while Date() < deadline {
            if let frame = frame(ofWindow: route.item), !DragHold.isHeld(frame, rowMinY: route.row.minY, rowHeight: route.row.height) {
                return true
            }
            try? await Task.sleep(nanoseconds: releasePoll)
        }
        return false
    }

    /// The press and the drag hold Command and count one click; the release holds Command and counts none.
    private static func event(_ type: CGEventType, at point: CGPoint, route: DragRoute, source: CGEventSource) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return nil }
        event.flags = .maskCommand
        event.setIntegerValueField(.mouseEventClickState, value: type == .leftMouseUp ? 0 : 1)
        event.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag)
        event.setIntegerValueField(InputOperations.itemWindowField, value: Int64(route.item))
        return event
    }

    /// While the drag holds the item, its window sits at the drag's position.
    private static func waitForWindow(_ item: UInt32, at point: CGPoint) async -> Bool {
        let deadline = Date().addingTimeInterval(followTimeout)
        while Date() < deadline {
            if let frame = frame(ofWindow: item), abs(frame.minX - point.x) <= followTolerance { return true }
            try? await Task.sleep(nanoseconds: followPoll)
        }
        return false
    }

    /// One window's frame, without reading the whole window list. The array holds the window number itself, not
    /// a number object; given number objects the call answers nothing, which made every move wait the full time.
    private static func frame(ofWindow id: UInt32) -> CGRect? {
        var values: [UnsafeRawPointer?] = [UnsafeRawPointer(bitPattern: UInt(id))]
        guard let ids = CFArrayCreate(nil, &values, 1, nil),
              let descriptions = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let bounds = descriptions.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }
}
