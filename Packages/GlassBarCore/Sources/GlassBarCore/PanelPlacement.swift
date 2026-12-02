import CoreGraphics

/// The parts of a display GlassBar needs. Coordinates are AppKit screen coordinates (origin at the bottom-left).
public struct ScreenGeometry: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Which points count as "on the menu bar".
public enum PointerRegions {
    public static func menuBarHeight(of screen: ScreenGeometry) -> CGFloat {
        max(0, screen.frame.maxY - screen.visibleFrame.maxY)
    }

    public static func screen(containing point: CGPoint, screens: [ScreenGeometry]) -> ScreenGeometry? {
        screens.first { $0.frame.contains(point) }
    }

    public static func isInsideMenuBar(_ point: CGPoint, screens: [ScreenGeometry]) -> Bool {
        guard let screen = screen(containing: point, screens: screens) else { return false }
        let height = menuBarHeight(of: screen)
        return height > 0 && point.y >= screen.frame.maxY - height
    }
}

/// Where the panel goes.
public enum PanelPlacement {
    /// The panel's frame: its right edge lines up with the anchor's right edge and its top sits `lift` points
    /// below the anchor. The panel is kept inside the screen's visible area. Without an anchor (the toggle is
    /// not on screen) the panel hangs below the menu bar at the right edge.
    public static func frame(anchor: CGRect?, panelSize: CGSize, lift: CGFloat, screen: ScreenGeometry) -> CGRect {
        let menuBarBottom = screen.frame.maxY - PointerRegions.menuBarHeight(of: screen)
        let right = anchor?.maxX ?? screen.visibleFrame.maxX
        let top = (anchor?.minY ?? menuBarBottom) - lift
        var origin = CGPoint(x: right - panelSize.width, y: top - panelSize.height)
        let lowestX = screen.visibleFrame.minX
        let highestX = max(lowestX, screen.visibleFrame.maxX - panelSize.width)
        origin.x = min(max(origin.x, lowestX), highestX)
        return CGRect(origin: origin, size: panelSize)
    }
}
