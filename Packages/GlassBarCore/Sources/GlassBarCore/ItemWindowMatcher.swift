import CoreGraphics

/// A status item window as the system reports it.
public struct StatusWindow: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let isDrawn: Bool

    public init(id: UInt32, frame: CGRect, isDrawn: Bool) {
        self.id = id
        self.frame = frame
        self.isDrawn = isDrawn
    }
}

/// One status item as its owning app reports it.
public struct AXStatusItem: Equatable, Sendable {
    public let id: ItemKey
    /// Only the horizontal centre identifies a window, so the vertical origin convention does not matter.
    public let frame: CGRect?
    /// Changes when the owning process or its element changes.
    public let instanceID: String

    public init(id: ItemKey, frame: CGRect?, instanceID: String) {
        self.id = id
        self.frame = frame
        self.instanceID = instanceID
    }

    fileprivate var centerX: CGFloat? {
        guard let frame, frame.width > 0, frame.height > 0, frame.midX.isFinite else { return nil }
        return frame.midX
    }
}

/// GlassBar's own two items. They are identified in the same sample as everyone else's.
public struct ControlItems: Equatable, Sendable {
    public let toggle: AXStatusItem
    public let separator: AXStatusItem
    public var all: [AXStatusItem] { [toggle, separator] }

    public init(toggle: AXStatusItem, separator: AXStatusItem) {
        self.toggle = toggle
        self.separator = separator
    }
}

/// The windows of GlassBar's own two items on one display.
public struct ControlWindows: Equatable, Sendable {
    /// Rounding can leave neighbouring status windows overlapping by a point.
    private static let placementTolerance: CGFloat = 1
    public let toggle: StatusWindow
    public let separator: StatusWindow

    public init(toggle: StatusWindow, separator: StatusWindow) {
        self.toggle = toggle
        self.separator = separator
    }

    /// Whether the separator is left of the toggle, as everything else assumes. Were it right of the toggle, a
    /// collapsed separator would push the toggle off screen.
    public var areInOrder: Bool {
        Self.areInOrder(separator: separator.frame, toggle: toggle.frame)
    }

    /// Compares the windows' middles, not their edges: right after a move the window list can show the separator
    /// with its old width and the toggle already in its new place, overlapping by a few points, and rounding
    /// overlaps neighbours by a point. Neither changes which one is on the left.
    public static func areInOrder(separator: CGRect, toggle: CGRect) -> Bool {
        separator.midX < toggle.midX
    }

    /// Whether a move has put an item where it was asked to go: left of the separator to be hidden,
    /// right of the toggle to be shown.
    public func hasPlaced(_ itemFrame: CGRect, collapsed: Bool) -> Bool {
        if collapsed {
            return itemFrame.maxX <= separator.frame.minX + Self.placementTolerance
        }
        return itemFrame.minX >= toggle.frame.maxX - Self.placementTolerance
    }
}

/// The window of one item on the requested display. `evidence` also explains why there is none.
public struct WindowMatch: Sendable {
    public let window: StatusWindow?
    public let evidence: String

    public init(window: StatusWindow?, evidence: String) {
        self.window = window
        self.evidence = evidence
    }
}

public struct WindowMatchResolution: Sendable {
    /// The display whose menu bar row the Accessibility positions describe.
    public let sourceDisplayID: UInt32?
    public let rowMatchCounts: [UInt32: Int]
    public let matches: [ItemKey: WindowMatch]

    public func controlWindows(for controls: ControlItems) -> ControlWindows? {
        guard let toggle = matches[controls.toggle.id]?.window,
              let separator = matches[controls.separator.id]?.window else { return nil }
        return ControlWindows(toggle: toggle, separator: separator)
    }
}

/// Matches Accessibility items to status windows without using window names.
///
/// Apps report positions on one menu bar row only: the row where the most items sit exactly on a window
/// centre. Other rows show the same items, so their windows are found by right-edge distance and width.
/// Positions of items that are off screen can be invalid while a window keeps its ID when the menu bar
/// collapses, so matches seen on drawn windows are remembered.
public struct ItemWindowMatcher: Sendable {
    private struct Binding: Sendable {
        let instanceID: String
        let windowID: UInt32
    }

    /// Ordered from weakest to strongest; the stronger claim wins a window that two items ask for.
    private enum Basis: Int, Comparable {
        case projected, remembered, centred

        static func < (lhs: Basis, rhs: Basis) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private struct Claim {
        let window: StatusWindow
        let basis: Basis
        let evidence: String
    }

    private var bindings: [UInt32: [ItemKey: Binding]] = [:]
    private static let centerTolerance: CGFloat = 1.5
    private static let signatureTolerance: CGFloat = 1.5
    /// A single coincidence must not decide which row Accessibility is reporting.
    private static let minimumRowMatches = 2

    public init() {}

    /// - Parameter windowsBeforeRead: The window list taken before the items were read. A window that moved
    ///   since then may now sit under a position that was reported before it arrived there.
    public mutating func resolve(observations: [AXStatusItem], rows: [MenuBarGeometry], targetDisplayID: UInt32,
                                 windowsBeforeRead: [StatusWindow]? = nil) -> WindowMatchResolution {
        let grouped = Dictionary(grouping: observations, by: \.id)
        let items = observations.filter { grouped[$0.id]?.count == 1 }
        forgetInvalidBindings(items: items, rows: rows)

        let centredByRow = Dictionary(uniqueKeysWithValues: rows.map { ($0.display.id, Self.centredWindows(items, row: $0)) })
        let counts = centredByRow.mapValues(\.count)
        let source = Self.reportingRow(rows: rows, counts: counts)
        let target = rows.first { $0.display.id == targetDisplayID }
        let reported = source.flatMap { centredByRow[$0.display.id] } ?? [:]
        let centred = reported.filter { Self.hasStayedInPlace($0.value, since: windowsBeforeRead) }

        var claims: [ItemKey: Claim] = [:]
        var matches: [ItemKey: WindowMatch] = [:]
        for item in items {
            if let source, source.display.id == targetDisplayID, let window = centred[item.id], let centerX = item.centerX {
                let offset = abs(centerX - window.frame.midX)
                claims[item.id] = Claim(window: window, basis: .centred,
                                        evidence: "AX centre on display \(targetDisplayID), off by \(offset)")
                continue
            }
            if let window = rememberedWindow(for: item.id, on: target) {
                claims[item.id] = Claim(window: window, basis: .remembered,
                                        evidence: "window remembered from an earlier visible AX match")
                continue
            }
            guard let target else {
                matches[item.id] = WindowMatch(window: nil, evidence: "display \(targetDisplayID) has no readable menu bar row")
                continue
            }
            guard let source else {
                matches[item.id] = WindowMatch(window: nil, evidence: "no single row leads in AX centre matches: \(counts)")
                continue
            }
            guard let sourceWindow = centred[item.id] else {
                let reason = reported[item.id] == nil
                    ? Self.uncentredReason(item, row: source)
                    : "window moved while the items were being read"
                matches[item.id] = WindowMatch(window: nil, evidence: reason)
                continue
            }
            guard Self.holdSameWindowWidths(source, target) else {
                matches[item.id] = WindowMatch(window: nil, evidence:
                    "displays \(source.display.id) and \(targetDisplayID) do not hold the same windows, so distances cannot be compared")
                continue
            }
            let counterparts = Self.counterparts(of: sourceWindow, from: source, in: target)
            guard counterparts.count == 1, let window = counterparts.first,
                  Self.hasStayedInPlace(window, since: windowsBeforeRead) else {
                matches[item.id] = WindowMatch(window: nil, evidence:
                    "no single settled window on display \(targetDisplayID) has the right-edge distance and width of window \(sourceWindow.id)")
                continue
            }
            claims[item.id] = Claim(window: window, basis: .projected, evidence:
                "right-edge distance and width of window \(sourceWindow.id) on display \(source.display.id)")
        }

        for claimants in Dictionary(grouping: claims, by: \.value.window.id).values where claimants.count > 1 {
            let strongest = claimants.map(\.value.basis).max()
            let strongestClaimants = claimants.filter { $0.value.basis == strongest }
            let winner = strongestClaimants.count == 1 ? strongestClaimants.first?.key : nil
            for (key, claim) in claimants where key != winner {
                claims[key] = nil
                matches[key] = WindowMatch(window: nil, evidence: "another item claims window \(claim.window.id)")
            }
        }
        for (key, claim) in claims {
            matches[key] = WindowMatch(window: claim.window, evidence: claim.evidence)
        }
        for (key, duplicates) in grouped where duplicates.count > 1 {
            matches[key] = WindowMatch(window: nil, evidence: "two items share this identity")
        }

        if let source {
            for item in items {
                guard let window = centred[item.id], window.isDrawn else { continue }
                remember(item, window: window, displayID: source.display.id)
            }
        }
        return WindowMatchResolution(sourceDisplayID: source?.display.id, rowMatchCounts: counts, matches: matches)
    }

    private mutating func forgetInvalidBindings(items: [AXStatusItem], rows: [MenuBarGeometry]) {
        let instances = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.instanceID) })
        // A row that cannot be read right now says nothing about its windows, so its bindings are kept.
        for row in rows {
            let windowIDs = Set(row.windows.map(\.id))
            bindings[row.display.id] = bindings[row.display.id]?.filter { key, binding in
                let isSameInstance = instances[key].map { $0 == binding.instanceID } ?? true
                return isSameInstance && windowIDs.contains(binding.windowID)
            }
        }
    }

    private func rememberedWindow(for key: ItemKey, on row: MenuBarGeometry?) -> StatusWindow? {
        guard let row, let binding = bindings[row.display.id]?[key] else { return nil }
        return row.windows.first { $0.id == binding.windowID }
    }

    private mutating func remember(_ item: AXStatusItem, window: StatusWindow, displayID: UInt32) {
        // A window belongs to one item, so a newer sighting replaces whoever held it.
        var displayBindings = bindings[displayID, default: [:]].filter { $0.value.windowID != window.id }
        displayBindings[item.id] = Binding(instanceID: item.instanceID, windowID: window.id)
        bindings[displayID] = displayBindings
    }

    private static func reportingRow(rows: [MenuBarGeometry], counts: [UInt32: Int]) -> MenuBarGeometry? {
        let bestCount = counts.values.max() ?? 0
        guard bestCount >= minimumRowMatches else { return nil }
        let bestRows = rows.filter { counts[$0.display.id] == bestCount }
        return bestRows.count == 1 ? bestRows.first : nil
    }

    private static func windows(centredAt centerX: CGFloat, in row: MenuBarGeometry) -> [StatusWindow] {
        row.windows.filter { $0.frame.width > 0 && abs($0.frame.midX - centerX) <= centerTolerance }
    }

    /// The items that sit on the centre of exactly one window which no other item sits on.
    private static func centredWindows(_ items: [AXStatusItem], row: MenuBarGeometry) -> [ItemKey: StatusWindow] {
        var candidates: [ItemKey: StatusWindow] = [:]
        for item in items {
            guard let centerX = item.centerX else { continue }
            let centredHere = windows(centredAt: centerX, in: row)
            if centredHere.count == 1 {
                candidates[item.id] = centredHere[0]
            }
        }
        let claimCounts = Dictionary(grouping: candidates.values, by: \.id).mapValues(\.count)
        return candidates.filter { claimCounts[$0.value.id] == 1 }
    }

    private static func uncentredReason(_ item: AXStatusItem, row: MenuBarGeometry) -> String {
        guard let centerX = item.centerX else { return "AX reports no usable frame" }
        let count = windows(centredAt: centerX, in: row).count
        if count == 1 {
            return "another item reports the same AX centre on display \(row.display.id)"
        }
        return "\(count) windows are centred on AX x \(centerX) on display \(row.display.id)"
    }

    private static func hasStayedInPlace(_ window: StatusWindow, since earlierWindows: [StatusWindow]?) -> Bool {
        guard let earlierWindows else { return true }
        return earlierWindows.contains {
            $0.id == window.id && abs($0.frame.midX - window.frame.midX) <= centerTolerance
        }
    }

    /// Rows may list the same items in another order. A missing or extra window shifts distances, and a
    /// neighbour of equal width could then stand exactly where the item is expected.
    private static func holdSameWindowWidths(_ first: MenuBarGeometry, _ second: MenuBarGeometry) -> Bool {
        let firstWidths = first.windows.map(\.frame.width).filter { $0 > 0 }.sorted()
        let secondWidths = second.windows.map(\.frame.width).filter { $0 > 0 }.sorted()
        guard firstWidths.count == secondWidths.count else { return false }
        return zip(firstWidths, secondWidths).allSatisfy { abs($0 - $1) <= signatureTolerance }
    }

    private static func counterparts(of window: StatusWindow, from source: MenuBarGeometry,
                                     in target: MenuBarGeometry) -> [StatusWindow] {
        let distance = source.rowRightEdge - window.frame.minX
        return target.windows.filter { candidate in
            let hasSameDistance = abs(target.rowRightEdge - candidate.frame.minX - distance) <= signatureTolerance
            let hasSameWidth = abs(candidate.frame.width - window.frame.width) <= signatureTolerance
            return hasSameDistance && hasSameWidth
        }
    }

    public static func state(for window: StatusWindow?, display: MenuBarDisplay) -> ItemPositionState {
        guard let window else { return .offScreen }
        guard window.frame.minX >= display.frame.minX, window.frame.maxX <= display.frame.maxX + 4 else { return .offScreen }
        return window.isDrawn && window.frame.intersects(display.frame) ? .onScreen : .notDrawn
    }
}
