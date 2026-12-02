import CoreGraphics

/// Where a Command drag of a status item goes, in the top-left-origin coordinates the window list uses. A
/// Command drag let go outside the menu bar removes the item from it, so every place a drag is let go is inside
/// the row's height: the release, and the cancel point used when the item's window has not followed the drag.
public struct DragRoute: Equatable, Sendable {
    public let item: UInt32
    /// The menu bar row the item is on.
    public let row: CGRect
    public let destination: CGPoint
    public let release: CGPoint
    /// Where to let go when the item's window has not followed: on screen, where dropping the item changes
    /// nothing harmful.
    public let cancel: CGPoint
    /// Showing an item puts the pointer on the destination first; hiding it does not, the destination being off
    /// screen.
    public let warpsFirst: Bool

    /// Onto the menu bar just right of the toggle: the drag to the toggle's right edge, three points down, the
    /// release at the same edge at the top of the row. That place is on screen and inside the bar, so it also
    /// serves when the window has not followed.
    public static func show(_ item: UInt32, rightOf toggle: CGRect) -> DragRoute {
        let edge = toggle.maxX
        let release = CGPoint(x: edge, y: toggle.minY)
        return DragRoute(item: item, row: toggle, destination: CGPoint(x: edge, y: toggle.minY + 3),
                         release: release, cancel: release, warpsFirst: true)
    }

    /// Drops the item with its left edge at `x` on its row (`MoveLanding`). An on-screen place is reached the way
    /// showing one is, and is also where a drag the window has not followed is let go. An off-screen place, left of
    /// the screen among the hidden items, is reached half way down the row (its bottom edge would already be
    /// outside the bar, where a release removes the item), and a drag the window has not followed is let go where the item is when that is on
    /// screen; only an item already off screen is let go at the destination.
    /// - Parameters:
    ///   - row: The menu bar row, in the window list's coordinates.
    ///   - screen: The display the row belongs to.
    public static func place(_ item: UInt32, from source: CGRect, atX x: CGFloat, row: CGRect, screen: CGRect) -> DragRoute {
        // Judged at the row's height, so that a row slid above the display is never reached by putting the
        // pointer there, which would land it on the display's top edge and pull the menu bar down.
        let isOnScreen = screen.contains(CGPoint(x: x, y: row.midY))
        if isOnScreen {
            let release = CGPoint(x: x, y: row.minY)
            return DragRoute(item: item, row: row, destination: CGPoint(x: x, y: row.minY + 3),
                             release: release, cancel: release, warpsFirst: true)
        }
        let point = CGPoint(x: x, y: row.midY)
        let sourceCentre = CGPoint(x: source.midX, y: row.midY)
        let isSourceOnScreen = screen.contains(sourceCentre)
        return DragRoute(item: item, row: row, destination: point, release: point,
                         cancel: isSourceOnScreen ? sourceCentre : point, warpsFirst: false)
    }

    /// Whether every place this route may let go of the item is within the menu bar's height.
    public var letsGoOnlyInsideTheBar: Bool {
        [release, cancel].allSatisfy { $0.y >= row.minY && $0.y < row.maxY }
    }
}
