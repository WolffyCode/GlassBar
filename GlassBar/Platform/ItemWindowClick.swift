import AppKit
import GlassBarCore

/// A right click on a status item wherever it is, hidden off screen or not, made the way the live matrix found the
/// app's own right-click menu opens for a hidden item: both events name the item's window in the raw window field
/// and carry no modifier; the press goes into the session stream and to GlassBar's own process, the release also
/// to Control Center, which owns the status item windows. No drag event is ever posted, so the item cannot be
/// moved or taken out of the menu bar.
///
/// The session stream moves the pointer towards the item, clamped to the screen's edge on the menu bar's height,
/// so the pointer is hidden throughout and put back afterwards. Were the window field ever ignored, the click
/// would land where the pointer was clamped; callers therefore only click an item whose window is still listed,
/// on a menu bar that is shown, so that nothing pulls the menu bar down.
@MainActor
enum ItemWindowClick {
    /// The live matrix held the button this long.
    private static let buttonHold: UInt64 = 30_000_000
    private static let escapeKeyCode: CGKeyCode = 53

    /// Returns false when the events could not be made, or the item's window is no longer listed.
    static func rightClick(window: CGWindowID) async -> Bool {
        guard let itemFrame = AccessibilityClient.statusWindows().first(where: { $0.id == window })?.frame else {
            Log.panel.error("right click not sent: window \(window) is no longer listed")
            return false
        }
        let point = CGPoint(x: itemFrame.midX, y: itemFrame.midY)
        guard let source = CGEventSource(stateID: .hidSystemState),
              let press = event(.rightMouseDown, at: point, window: window, source: source),
              let release = event(.rightMouseUp, at: point, window: window, source: source) else { return false }
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let controlCenter = InputOperations.statusWindowOwner()
        let pointer = CGEvent(source: nil)?.location ?? .zero

        CursorConcealment.hide()
        defer { CursorConcealment.show() }
        press.post(tap: .cgSessionEventTap)
        press.postToPid(ownProcess)
        try? await Task.sleep(nanoseconds: buttonHold)
        release.post(tap: .cgSessionEventTap)
        release.postToPid(ownProcess)
        if let controlCenter { release.postToPid(controlCenter) }
        await PointerReturn.restore(to: pointer, after: point)
        return true
    }

    /// Escape delivered to one app only, which closes the menu it has open and reaches nothing else.
    static func pressEscape(in pid: pid_t) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: escapeKeyCode, keyDown: false) else { return }
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag)
            event.postToPid(pid)
        }
    }

    private static func event(_ type: CGEventType, at point: CGPoint, window: CGWindowID, source: CGEventSource) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .right) else { return nil }
        event.flags = []
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.setIntegerValueField(.eventSourceUserData, value: InputOperations.eventTag)
        event.setIntegerValueField(InputOperations.itemWindowField, value: Int64(window))
        return event
    }
}
