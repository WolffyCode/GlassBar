import CoreGraphics

/// Where a panel icon is, in AppKit screen coordinates (origin at the bottom-left of the primary display).
public struct PopupAnchor: Equatable, Sendable {
    public let icon: CGRect
    public let panel: CGRect
    /// The part of the panel's display that windows may use.
    public let visibleFrame: CGRect
    public let primaryDisplayHeight: CGFloat

    public init(icon: CGRect, panel: CGRect, visibleFrame: CGRect, primaryDisplayHeight: CGFloat) {
        self.icon = icon
        self.panel = panel
        self.visibleFrame = visibleFrame
        self.primaryDisplayHeight = primaryDisplayHeight
    }
}

/// Puts a window that a pressed item opened just below the panel, centred under the icon, the way the menu
/// bar puts it under the item.
public enum PopupPlacement {
    public static let gap: CGFloat = 4
    /// Accessibility reports positions in whole points; anything closer counts as where it was put.
    public static let tolerance: CGFloat = 2

    /// The window's top-left corner in the top-left-origin coordinates Accessibility uses. It stays inside the
    /// visible frame; a window taller than that keeps its top edge visible.
    public static func origin(for size: CGSize, under anchor: PopupAnchor) -> CGPoint {
        let visible = anchor.visibleFrame
        let centredX = anchor.icon.midX - size.width / 2
        let x = min(max(centredX, visible.minX), max(visible.minX, visible.maxX - size.width))
        let belowPanel = anchor.panel.minY - gap
        let lowestTop = visible.minY + size.height
        let top = min(max(belowPanel, lowestTop), visible.maxY)
        return CGPoint(x: x, y: anchor.primaryDisplayHeight - top)
    }

    public static func isPlaced(_ frame: CGRect, at origin: CGPoint) -> Bool {
        abs(frame.minX - origin.x) <= tolerance && abs(frame.minY - origin.y) <= tolerance
    }
}
