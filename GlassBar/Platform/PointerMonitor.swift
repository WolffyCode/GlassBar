import AppKit
import GlassBarCore

/// Watches the pointer and reports when it enters or leaves the menu bar and the panel.
///
/// Every global pointer event wakes the app, so pointer motion is followed only while `PointerInterest` says it
/// matters; otherwise only presses and releases are, and the pointer moving costs nothing.
@MainActor
final class PointerMonitor {
    enum Signal {
        case enteredMenuBar
        case leftMenuBar
        case enteredPanel
        case leftPanel
        /// At a point in top-left-origin screen coordinates, when the event carries one.
        case clickedOutside(CGPoint?)
        case beganMenuBarDrag(displayID: UInt32)
        case endedMenuBarDrag(MenuBarDragState.Result)
    }

    var onSignal: ((Signal) -> Void)?
    /// The panel's frame while it is visible.
    var panelFrame: () -> CGRect? = { nil }
    /// The menu bar of the selected display, for entering and leaving it.
    var menuBarFrame: () -> CGRect? = { nil }
    /// The display whose menu bar holds a point in window coordinates, whichever display is selected.
    var menuBarDisplayID: (CGPoint) -> UInt32? = { _ in nil }

    /// The panel's phase; motion is followed while the panel is not closed.
    var panelPhase: PanelPhase = .closed {
        didSet { updateMonitors() }
    }

    private static let presses: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
    private static let motion: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isFollowingMotion = false
    private var drag = MenuBarDragState()
    private var inMenuBar = false
    private var inPanel = false

    func start() {
        install(followingMotion: false)
    }

    /// Follows motion when it starts to matter, and then reports where the pointer already is, since nothing
    /// tracked it while it was not followed.
    private func updateMonitors() {
        let wantsMotion = PointerInterest.followsMotion(panelPhase: panelPhase, isDraggingInMenuBar: drag.isEditing)
        guard wantsMotion != isFollowingMotion else { return }
        install(followingMotion: wantsMotion)
        if wantsMotion { reportRegions() }
    }

    private func install(followingMotion: Bool) {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        isFollowingMotion = followingMotion
        let events = followingMotion ? Self.presses.union(Self.motion) : Self.presses
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    private func reportRegions() {
        let location = NSEvent.mouseLocation
        report(inMenuBar: menuBarFrame()?.contains(location) ?? false, inPanel: panelFrame()?.contains(location) ?? false)
    }

    private func report(inMenuBar menuBar: Bool, inPanel panel: Bool) {
        if menuBar != inMenuBar {
            inMenuBar = menuBar
            onSignal?(menuBar ? .enteredMenuBar : .leftMenuBar)
        }
        if panel != inPanel {
            inPanel = panel
            onSignal?(panel ? .enteredPanel : .leftPanel)
        }
    }

    private func handle(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != InputOperations.eventTag else { return }
        let location = NSEvent.mouseLocation
        let menuBar = menuBarFrame()?.contains(location) ?? false
        let panel = panelFrame()?.contains(location) ?? false

        let commandHeld = event.modifierFlags.contains(.command)
        // Finding every menu bar reads the window list, too costly to repeat for ordinary pointer events.
        if event.type == .leftMouseDown, commandHeld, let point = event.cgEvent?.location {
            let displayID = menuBarDisplayID(point)
            if drag.begin(commandHeld: commandHeld, inMenuBar: displayID != nil), let displayID {
                updateMonitors()
                onSignal?(.beganMenuBarDrag(displayID: displayID))
            }
        }
        if event.type == .leftMouseDragged { drag.recordMovement() }
        if event.type == .leftMouseUp, let result = drag.end() {
            updateMonitors()
            onSignal?(.endedMenuBarDrag(result))
        }

        report(inMenuBar: menuBar, inPanel: panel)
        let isMouseDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        if isMouseDown, !menuBar, !panel {
            onSignal?(.clickedOutside(event.cgEvent?.location))
        }
    }
}
