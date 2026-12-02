import CoreGraphics
import Foundation

/// The side of the GlassBar toggle an item belongs to.
public enum ItemMouseButton: String, Sendable, Equatable { case left, right }

/// Where an item currently is relative to the screen.
public enum ItemPositionState: Sendable, Equatable {
    case onScreen
    /// The system currently does not draw this item.
    case notDrawn
    /// Pushed past the left edge, or its position is unknown.
    case offScreen
}

/// Stable identity of a status item: the owning app plus its index among that app's items.
public struct ItemKey: Hashable, Codable, Sendable {
    public let bundleID: String
    public let slot: Int

    public init(bundleID: String, slot: Int) {
        self.bundleID = bundleID
        self.slot = slot
    }
}

/// One status item as currently seen in the menu bar.
public struct BarItem: Identifiable, Hashable, Sendable {
    public let id: ItemKey
    public let bundleID: String
    public let appName: String
    public let title: String
    /// Accessibility frame in top-left-origin screen coordinates, when it is reliable.
    public let frame: CGRect?
    public let windowID: UInt32?
    /// Changes when the owning process or its Accessibility element changes.
    public let instanceID: String
    public let matchEvidence: String
    public let positionState: ItemPositionState

    public init(id: ItemKey, bundleID: String, appName: String, title: String, frame: CGRect?, positionState: ItemPositionState, windowID: UInt32? = nil, instanceID: String = "", matchEvidence: String = "unverified") {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.frame = frame
        self.positionState = positionState
        self.windowID = windowID
        self.instanceID = instanceID
        self.matchEvidence = matchEvidence
    }

    /// Horizontal position used for ordering; nil when the position is unknown.
    public var sortX: CGFloat? {
        positionState == .offScreen ? nil : frame?.minX
    }
}

/// A snapshot of every third-party status item.
public struct Inventory: Sendable, Equatable {
    public let items: [BarItem]
    public let windows: [StatusWindow]
    /// GlassBar's own windows from the same read; nil when either could not be identified.
    public let controls: ControlWindows?
    /// Status items an app keeps that are on no menu bar at all, for instance after a Command drag out of the
    /// bar. They are not among `items`; a later read lists them again once they are back.
    public let itemsOffMenuBar: [ItemKey]
    public let timestamp: Date

    public init(items: [BarItem], timestamp: Date = Date(), windows: [StatusWindow] = [], controls: ControlWindows? = nil,
                itemsOffMenuBar: [ItemKey] = []) {
        self.items = items
        self.timestamp = timestamp
        self.windows = windows
        self.controls = controls
        self.itemsOffMenuBar = itemsOffMenuBar
    }
}

/// Whether a status item is on a menu bar at all. Accessibility reports an item on a menu bar at the top of that
/// bar's row, hidden or not (3 points down on a 30-point bar, also far off screen to the left); an item on no
/// menu bar reports no frame, or one above every row, such as y = -1 for an item dragged out of the bar.
public enum MenuBarPresence {
    private static let tolerance: CGFloat = 0.5

    /// - Parameter rows: Every display's menu bar row, in the same top-left-origin coordinates.
    public static func isOnMenuBar(_ accessibilityFrame: CGRect?, rows: [CGRect]) -> Bool {
        guard let frame = accessibilityFrame else { return false }
        return rows.contains { frame.minY >= $0.minY - tolerance && frame.minY < $0.maxY }
    }
}

extension Inventory {
    /// Whether this read no longer knows the window of something `previous` had identified and that still exists.
    public func losesIdentifications(of previous: Inventory) -> Bool {
        if previous.controls != nil, controls == nil { return true }
        let identified = Set(previous.items.filter { $0.windowID != nil }.map(\.id))
        return items.contains { $0.windowID == nil && identified.contains($0.id) }
    }
}
