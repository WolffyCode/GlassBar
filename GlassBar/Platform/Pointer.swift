import AppKit
import CoreGraphics
import GlassBarCore

/// Posts real pointer events: what a physical click does, at a position of our choosing.
@MainActor
enum Pointer {
    private static let sequence = ClickSequence()
    /// Long enough for the menu bar to see the pointer arrive, and for a button press to register.
    private static let moveDelay: UInt64 = 10_000_000
    private static let buttonDelay: UInt64 = 30_000_000
    /// Where the pointer is now, in top-left-origin screen coordinates.
    static var location: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    static func isNear(_ a: CGPoint, _ b: CGPoint, tolerance: CGFloat = 4) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
    }

    /// Moves the pointer and announces it, so an auto-hiding menu bar notices that the pointer left.
    static func move(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        do {
            try postMovement(to: point, deltaY: 0)
        } catch {
            Log.engine.error("pointer moved to \(point) without an event: \(error)")
        }
    }

    /// Moves the pointer the way hardware does at a top edge: with an event that still points upwards.
    /// It does not warp, because every warp briefly suppresses the user's own input.
    static func push(againstTopEdgeAt point: CGPoint) throws {
        try postMovement(to: point, deltaY: -1)
    }

    private static func postMovement(to point: CGPoint, deltaY: Int64) throws {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) else {
            throw PointerError.cannotCreateEvent
        }
        moved.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag)
        moved.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
        moved.post(tap: .cghidEventTap)
    }

    /// Moves the pointer to `point` and clicks there, the way a person would.
    /// `checkBeforeDown` may still call the click off; once the button is down the click always completes.
    static func click(at point: CGPoint, button: ItemMouseButton, checkBeforeDown: () throws -> Void) async throws -> Bool {
        let mouseButton: CGMouseButton = button == .left ? .left : .right
        let downType: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
        let upType: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
        guard let source = CGEventSource(stateID: .hidSystemState),
              let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: mouseButton),
              let down = CGEvent(mouseEventSource: source, mouseType: downType, mouseCursorPosition: point, mouseButton: mouseButton),
              let up = CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: point, mouseButton: mouseButton) else {
            throw PointerError.cannotCreateEvent
        }
        for event in [moved, down, up] { event.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag) }
        return try await sequence.perform(move: {
            CGWarpMouseCursorPosition(point)
            moved.post(tap: .cghidEventTap)
        }, down: {
            down.post(tap: .cghidEventTap)
        }, up: {
            up.post(tap: .cghidEventTap)
        }, pause: { phase in
            let delay = phase == .beforeDown ? moveDelay : buttonDelay
            try await Task.sleep(nanoseconds: delay)
            if phase == .beforeDown { try checkBeforeDown() }
        })
    }

    private enum PointerError: Error {
        case cannotCreateEvent
    }
}
