import AppKit

/// Hides the pointer while GlassBar moves it for a drag, so that the user does not see it jump to the menu bar
/// and back. The window server lets only the frontmost app hide the pointer unless the connection asks for
/// it, which takes a private call.
@MainActor
enum CursorConcealment {
    private static let backgroundCursorProperty = "SetsCursorInBackground" as CFString
    private(set) static var mayHideInBackground = false
    private(set) static var isHidden = false

    static func hide() {
        guard !isHidden else { return }
        if !mayHideInBackground {
            let connection = CGSMainConnectionID()
            let result = CGSSetConnectionProperty(connection, connection, backgroundCursorProperty, kCFBooleanTrue)
            mayHideInBackground = result == .success
            if !mayHideInBackground {
                Log.engine.error("the window server refused hiding the pointer in the background: \(result.rawValue)")
            }
        }
        isHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
    }

    /// Always balances `hide`, whatever happened in between.
    static func show() {
        guard isHidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        isHidden = false
    }
}
