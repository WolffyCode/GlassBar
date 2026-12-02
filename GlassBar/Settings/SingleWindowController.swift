import AppKit
import SwiftUI

/// Owns one window that shows a SwiftUI view. The window is built when it is shown and let go when it closes,
/// so that a closed window keeps no view hierarchy observing GlassBar's state and redrawing for nobody.
@MainActor
final class SingleWindowController: NSObject, NSWindowDelegate {
    private let title: String
    private let size: NSSize
    private let hasGlassBackground: Bool
    private var window: NSWindow?

    /// A window with a glass background paints nothing of its own: its view reaches under a transparent title
    /// bar and brings the materials, no title is drawn, and `size` is the whole window.
    init(title: String, size: NSSize, hasGlassBackground: Bool = false) {
        self.title = title
        self.size = size
        self.hasGlassBackground = hasGlassBackground
        super.init()
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    func close() {
        window?.close()
    }

    func show<Content: View>(rootView: Content) {
        if window == nil {
            let window = makeWindow(rootView: rootView)
            window.delegate = self
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Builds the window without putting it on screen, so that its setup can be inspected.
    func makeWindow<Content: View>(rootView: Content) -> NSWindow {
        var styleMask: NSWindow.StyleMask = [.titled, .closable]
        if hasGlassBackground { styleMask.insert(.fullSizeContentView) }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: rootView)
        if hasGlassBackground {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            // SwiftUI would otherwise resize the window by the height of the title bar the content reaches under.
            hostingView.sizingOptions = []
        }
        window.contentView = hostingView
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.delegate = nil
        closing.contentView = nil
        window = nil
    }
}
