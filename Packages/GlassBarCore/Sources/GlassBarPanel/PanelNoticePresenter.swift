import AppKit
import GlassBarCore

/// Shows a message in a small piece of glass below the panel, once, and takes it away again after a moment.
/// It is a window of its own, so that it neither resizes the panel nor catches clicks.
@MainActor
public final class PanelNoticePresenter {
    private static let lifetime: TimeInterval = 3.2
    private static let fadeDuration: TimeInterval = 0.2
    private static let removalTimeout: TimeInterval = 0.5
    private static let gapBelowPanel: CGFloat = 6
    private static let slideDistance: CGFloat = 4

    public var material: GlassMaterial = .standard {
        didSet { glass.material = material }
    }

    private let noticeView = PanelNoticeView()
    private let glass: PanelGlassView
    private let window: NSPanel
    private var presentedText: String?
    private var expiry: DispatchWorkItem?
    /// Counts appearances and disappearances, so that the end of an old fade cannot remove a newer message.
    private var revision = 0

    public init() {
        glass = PanelGlassView(content: noticeView, cornerRadius: PanelNoticeView.cornerRadius)
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = glass
    }

    /// Shows `text` below the panel unless it has been shown already; nil takes the current message away.
    public func present(_ text: String?, below panelFrame: CGRect, within visibleFrame: CGRect, of panel: NSWindow) {
        guard let text else {
            reset()
            return
        }
        guard text != presentedText else {
            // The panel may have changed width under a message that is still up.
            if window.parent != nil { window.setFrame(frame(for: window.frame.size, below: panelFrame, within: visibleFrame), display: true) }
            return
        }
        presentedText = text
        revision += 1
        let target = frame(for: noticeView.show(text), below: panelFrame, within: visibleFrame)
        let start = PanelMotion.isReduced ? target : target.offsetBy(dx: 0, dy: Self.slideDistance)
        window.level = panel.level
        window.collectionBehavior = panel.collectionBehavior
        window.alphaValue = 0
        window.setFrame(start, display: true)
        panel.addChildWindow(window, ordered: .below)
        window.invalidateShadow()
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            context.timingFunction = PanelMotion.settle
            window.animator().alphaValue = 1
            window.animator().setFrame(target, display: true)
        }
        expiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fadeOut() }
        }
        self.expiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lifetime, execute: expiry)
    }

    /// Takes the message away and forgets it, so that the same one is shown again after the next click.
    public func reset() {
        presentedText = nil
        fadeOut()
    }

    private func fadeOut() {
        expiry?.cancel()
        expiry = nil
        guard window.parent != nil else { return }
        revision += 1
        let fadingRevision = revision
        let remove: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, revision == fadingRevision else { return }
            window.parent?.removeChildWindow(window)
            window.orderOut(nil)
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeDuration
            window.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { remove() }
        })
        // Animations do not advance while the screen is locked; never let that keep the message around.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.removalTimeout, execute: remove)
    }

    /// Right-aligned with the panel and just below it, kept on the screen.
    private func frame(for size: CGSize, below panelFrame: CGRect, within visibleFrame: CGRect) -> CGRect {
        let x = max(visibleFrame.minX, min(panelFrame.maxX, visibleFrame.maxX) - size.width)
        let y = panelFrame.minY - Self.gapBelowPanel - size.height
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
