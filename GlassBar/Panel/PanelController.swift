import AppKit
import GlassBarCore
import GlassBarPanel

/// The floating glass panel that lists the hidden items.
@MainActor
final class PanelController {
    private struct Placement {
        let anchor: CGRect?
        let screen: ScreenGeometry
    }

    private static let showDuration: TimeInterval = 0.22
    private static let hideDuration: TimeInterval = 0.16
    private static let resizeDuration: TimeInterval = 0.18
    private static let hideTimeout: TimeInterval = 0.5
    private static let slideDistance: CGFloat = 6
    private static let menuGap: CGFloat = 4
    /// Bit of `NSEvent.pressedMouseButtons` for the right button.
    private static let rightButtonMask = 1 << 1
    var onItemPressed: ((ItemKey, ItemMouseButton) -> Void)?
    /// Called when the style changed while the panel is visible, so the owner can redraw it.
    var onStyleChanged: (() -> Void)?

    private var style: PanelStyle
    private let row: PanelRowView
    private let panel: NSPanel
    private let glass: PanelGlassView
    private let notices = PanelNoticePresenter()
    private var visibility = PanelVisibility()
    private var placement: Placement?
    /// Where the open panel belongs; its window may still be on the way there.
    private var restingFrame = CGRect.zero
    var isVisible: Bool { visibility.isPresented }

    /// The panel's frame while it is visible; nil otherwise.
    var frame: CGRect? {
        isVisible ? panel.frame : nil
    }

    init(style: PanelStyle) {
        self.style = style
        row = PanelRowView(style: style)
        glass = PanelGlassView(content: row, cornerRadius: style.cornerRadius)

        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        row.onItemPressed = { [weak self] key, button in
            // A click starts over: an old message goes, and the same one may appear again.
            self?.notices.reset()
            self?.traceHit(key, button: button)
            self?.onItemPressed?(key, button)
        }
        panel.animationBehavior = .none
        panel.contentView = glass
    }

    /// Applies the appearance settings. Redrawing a visible panel is the owner's job (`onStyleChanged`).
    func apply(metrics: PanelMetrics, material: GlassMaterial, highlight: Bool) {
        let changed = metrics != style.metrics || highlight != style.highlightEnabled
        style.metrics = metrics
        style.highlightEnabled = highlight
        row.style = style
        glass.material = material
        notices.material = material
        if changed, isVisible { onStyleChanged?() }
    }

    /// Opens the panel below an anchor, or updates an open one in place. The position is decided when it
    /// opens, so that refreshes do not make it jump; content that looks the same changes nothing.
    func show(_ content: PanelContent, icons: IconProvider, anchor: CGRect?, screen: ScreenGeometry) {
        if isVisible, let placement {
            if content != row.content {
                restingFrame = frame(for: row.show(content, icons: icons), placement: placement)
                resize(to: restingFrame)
            }
            // Offered even for unchanged content: a click took the message away, and the next failure may repeat it.
            notices.present(content.notice, below: restingFrame, within: placement.screen.visibleFrame, of: panel)
            return
        }
        let placement = Placement(anchor: anchor, screen: screen)
        self.placement = placement
        restingFrame = frame(for: row.show(content, icons: icons), placement: placement)
        guard visibility.show() else { return }
        fadeIn(to: restingFrame)
        notices.present(content.notice, below: restingFrame, within: placement.screen.visibleFrame, of: panel)
    }

    /// Marks the icon whose menu or window is open; nil when none is.
    func setActiveItem(_ key: ItemKey?) {
        row.activeItem = key
    }

    /// How a menu popped up under an icon ended.
    enum MenuEnd: Equatable {
        case chosen
        case dismissed
        /// Closed by pressing another panel icon. Menu tracking swallows that press, so it is reported here.
        case dismissedByPress(ItemKey, ItemMouseButton)
    }

    /// Pops a menu up under an icon; nil when the icon is not showing. Blocks until the menu closes.
    func popUp(_ menu: NSMenu, under key: ItemKey) -> MenuEnd? {
        guard isVisible, let slot = row.slot(for: key) else { return nil }
        // Slot coordinates grow upwards; this puts the menu just below the panel's bottom edge.
        let location = NSPoint(x: 0, y: -(style.padding + Self.menuGap))
        guard !menu.popUp(positioning: nil, at: location, in: slot) else { return .chosen }
        guard let (pressed, button) = iconPressedToEndTracking(), pressed != key else { return .dismissed }
        return .dismissedByPress(pressed, button)
    }

    /// The panel icon under a mouse press that ended menu tracking, if that is what ended it.
    private func iconPressedToEndTracking() -> (ItemKey, ItemMouseButton)? {
        let button: ItemMouseButton
        switch NSApp.currentEvent?.type {
        case .leftMouseDown?: button = .left
        case .rightMouseDown?: button = .right
        default:
            // The ending event is not always kept; a button still held tells the same.
            let held = NSEvent.pressedMouseButtons
            guard held != 0 else { return nil }
            button = held & Self.rightButtonMask != 0 ? .right : .left
        }
        let pointer = NSEvent.mouseLocation
        for icon in row.content?.icons ?? [] {
            guard let slot = row.slot(for: icon.id) else { continue }
            let iconFrame = panel.convertToScreen(slot.convert(slot.bounds, to: nil))
            guard iconFrame.contains(pointer) else { continue }
            traceHit(icon.id, button: button)
            return (icon.id, button)
        }
        return nil
    }

    /// Where a window opened for an icon goes; nil when the panel does not show the icon.
    func popupAnchor(under key: ItemKey) -> PopupAnchor? {
        guard isVisible, let slot = row.slot(for: key), let screen = panel.screen,
              let primary = NSScreen.screens.first else { return nil }
        let icon = panel.convertToScreen(slot.convert(slot.bounds, to: nil))
        return PopupAnchor(icon: icon, panel: panel.frame, visibleFrame: screen.visibleFrame, primaryDisplayHeight: primary.frame.maxY)
    }

    /// Enough to tell afterwards whether a click reached the icon under the pointer.
    private func traceHit(_ key: ItemKey, button: ItemMouseButton) {
        let icons = row.content?.icons ?? []
        let index = icons.firstIndex { $0.id == key }
        let iconFrame = row.slot(for: key).map { panel.convertToScreen($0.convert($0.bounds, to: nil)) }
        let name = index.map { icons[$0].appName } ?? "unknown"
        Log.panel.info("panel hit \(button.rawValue) pointer=\(NSEvent.mouseLocation) icon=\(String(describing: iconFrame)) index=\(index.map(String.init) ?? "none") of \(icons.count) item=\(key.bundleID)#\(key.slot) app=\(name)")
    }

    func hide(animated: Bool) {
        guard visibility.isVisible else { return }
        let token = visibility.hide()
        notices.reset()
        row.activeItem = nil
        let finish: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, visibility.completeHide(token) else { return }
            panel.orderOut(nil)
        }
        guard animated else {
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.hideDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            if !PanelMotion.isReduced {
                panel.animator().setFrame(panel.frame.offsetBy(dx: 0, dy: Self.slideDistance), display: true)
            }
        }, completionHandler: {
            MainActor.assumeIsolated { finish() }
        })
        // Animations do not advance while the screen is locked; never let that keep the panel around.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideTimeout, execute: finish)
    }

    private func frame(for size: CGSize, placement: Placement) -> CGRect {
        PanelPlacement.frame(anchor: placement.anchor, panelSize: size, lift: style.metrics.lift, screen: placement.screen)
    }

    /// An open panel glides to its new width. Going through the animator also replaces a fade-in that is still
    /// moving the window.
    private func resize(to target: CGRect) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = PanelMotion.isReduced ? 0 : Self.resizeDuration
            context.timingFunction = PanelMotion.settle
            panel.animator().setFrame(target, display: true)
        }, completionHandler: { [panel] in
            MainActor.assumeIsolated { panel.invalidateShadow() }
        })
    }

    /// Fades the whole window. Animating layers inside it instead breaks the glass material and the shadow
    /// until the animation ends, which shows as a flash.
    private func fadeIn(to target: CGRect) {
        // A panel that is still fading out carries on from where it is.
        if !panel.isVisible {
            let start = PanelMotion.isReduced ? target : target.offsetBy(dx: 0, dy: Self.slideDistance)
            panel.alphaValue = 0
            panel.setFrame(start, display: true)
        }
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.showDuration
            context.timingFunction = PanelMotion.settle
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }
}
