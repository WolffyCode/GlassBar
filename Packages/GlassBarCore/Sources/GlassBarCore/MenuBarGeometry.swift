import CoreGraphics

public struct MenuBarDisplay: Equatable, Sendable {
    public let id: UInt32
    /// Global CG display coordinates; the primary display's top-left is the origin.
    public let frame: CGRect

    public init(id: UInt32, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

/// One menu bar row and the display it belongs to. Multiple active rows remain unsupported.
public struct MenuBarGeometry: Equatable, Sendable {
    public let display: MenuBarDisplay
    public let windows: [StatusWindow]
    private let primaryDisplayHeight: CGFloat
    private static let rightEdgeTolerance: CGFloat = 4
    private static let rowTolerance: CGFloat = 1

    public var rowRightEdge: CGFloat { windows.map(\.frame.maxX).max() ?? display.frame.maxX }

    public var isMenuBarVisible: Bool {
        windows.contains { $0.isDrawn } && abs((windows.first?.frame.minY ?? .infinity) - display.frame.minY) <= Self.rowTolerance
    }

    /// The windows with these IDs, once the menu bar is in place and every one of them is drawn.
    public func drawnWindows(_ ids: [UInt32]) -> [StatusWindow]? {
        guard isMenuBarVisible else { return nil }
        let drawn = ids.compactMap { id in windows.first { $0.id == id && $0.isDrawn } }
        return drawn.count == ids.count ? drawn : nil
    }

    /// Where the row of status windows is now, in window coordinates: at the display's top, or above it while a
    /// full-screen app has the menu bar slid away.
    public var rowBand: CGRect {
        CGRect(x: display.frame.minX, y: windows.first?.frame.minY ?? display.frame.minY, width: display.frame.width,
               height: windows.map(\.frame.height).max() ?? 0)
    }

    /// The strip of the display the menu bar covers when it shows, in window coordinates.
    public var menuBarBand: CGRect {
        CGRect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width,
               height: windows.map(\.frame.height).max() ?? 0)
    }

    public static func resolve(displays: [MenuBarDisplay], primaryDisplayID: UInt32, windows: [StatusWindow], selectedDisplayID: UInt32? = nil) -> MenuBarGeometry? {
        guard let primary = displays.first(where: { $0.id == primaryDisplayID }),
              let display = displays.first(where: { $0.id == (selectedDisplayID ?? primaryDisplayID) }) else { return nil }
        let valid = windows.filter { $0.frame.minY.isFinite && $0.frame.width >= 0 && $0.frame.height > 0 }
        let rows = Dictionary(grouping: valid, by: { Int($0.frame.minY.rounded()) }).values
        let candidates = rows.filter { row in
            guard let right = row.map(\.frame.maxX).max(), let top = row.first?.frame.minY else { return false }
            let alignsRight = abs(right - display.frame.maxX) <= rightEdgeTolerance
            let atTop = abs(top - display.frame.minY) <= rowTolerance
            let hiddenAbove = top < display.frame.minY && !row.contains { $0.isDrawn }
            return alignsRight && (atTop || hiddenAbove)
        }
        let visible = candidates.filter { $0.contains { $0.isDrawn } }
        let selected = visible.isEmpty ? candidates : visible
        guard selected.count == 1, let row = selected.first else { return nil }
        return MenuBarGeometry(display: display, windows: row.sorted { $0.frame.minX < $1.frame.minX }, primaryDisplayHeight: primary.frame.height)
    }

    public func appKitFrame(from windowFrame: CGRect) -> CGRect {
        CGRect(x: windowFrame.minX, y: primaryDisplayHeight - windowFrame.maxY,
               width: windowFrame.width, height: windowFrame.height)
    }

    public func windowFrame(from appKitFrame: CGRect) -> CGRect {
        CGRect(x: appKitFrame.minX, y: primaryDisplayHeight - appKitFrame.maxY,
               width: appKitFrame.width, height: appKitFrame.height)
    }

    public var fallbackPanelAnchor: CGRect? {
        let drawn = windows.filter { $0.isDrawn && $0.frame.intersects(display.frame) }
        guard let leftmost = drawn.min(by: { $0.frame.minX < $1.frame.minX }) else { return nil }
        let anchor = appKitFrame(from: leftmost.frame)
        return CGRect(x: anchor.minX, y: anchor.minY, width: 0, height: anchor.height)
    }
}

/// Whether a moved item can safely be let go on a menu bar right now. A full-screen app, or the setting that
/// hides the menu bar, slides the whole row of status windows above the display: every place to let go is then
/// off screen, the pointer posted there lands on the display's top edge, which pulls the menu bar down, and
/// whether a release there still counts as on the menu bar, rather than as dragging the item off it (which
/// removes it), has not been shown. So moves wait for the menu bar to show.
public enum MenuBarRowState: Equatable, Sendable {
    case shown
    /// Above the display: slid away by a full-screen app or by hiding the menu bar.
    case slidAway
    /// On the display but not drawn, for instance because another display's menu bar is the one in use.
    case notDrawn

    private static let tolerance: CGFloat = 1

    /// - Parameters:
    ///   - row: Where a window of the row is, such as the toggle, in the window list's coordinates.
    ///   - display: The display the row belongs to.
    public init(row: CGRect, isDrawn: Bool, display: CGRect) {
        if row.minY < display.minY - Self.tolerance {
            self = .slidAway
        } else {
            self = isDrawn ? .shown : .notDrawn
        }
    }
}
