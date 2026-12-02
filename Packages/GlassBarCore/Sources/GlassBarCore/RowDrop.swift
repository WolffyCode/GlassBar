import CoreGraphics

/// Where a dragged row would land: in which group, and after how many of the rows shown there.
public struct DropSlot: Equatable, Sendable {
    public let collapsed: Bool
    /// The number of shown rows above it, the dragged row not counted.
    public let index: Int

    public init(collapsed: Bool, index: Int) {
        self.collapsed = collapsed
        self.index = index
    }
}

/// Dropping a row of the icons page. The page may show only the rows a search lets through, so a drop is judged by
/// the rows in sight: the item goes just before the row it is dropped above, or just after the last shown row when
/// dropped below it.
public extension ItemOrder {
    func keys(collapsed: Bool) -> [ItemKey] {
        collapsed ? hidden : visible
    }

    func filter(_ isIncluded: (ItemKey) -> Bool) -> ItemOrder {
        ItemOrder(hidden: hidden.filter(isIncluded), visible: visible.filter(isIncluded))
    }

    /// nil for an item in neither group.
    func slot(of key: ItemKey) -> DropSlot? {
        if let index = hidden.firstIndex(of: key) { return DropSlot(collapsed: true, index: index) }
        guard let index = visible.firstIndex(of: key) else { return nil }
        return DropSlot(collapsed: false, index: index)
    }

    /// The move that dropping a row on a slot asks for; nil when the row is put back where it was picked up, which
    /// asks for nothing even if rows a search leaves out lie around it.
    /// - Parameter shown: The rows in sight, each group a subset of this one's in the same order.
    func placement(dropping key: ItemKey, on slot: DropSlot, among shown: ItemOrder) -> MovePlacement? {
        guard slot != shown.slot(of: key) else { return nil }
        let others = shown.keys(collapsed: slot.collapsed).filter { $0 != key }
        if slot.index < others.count {
            return MovePlacement(collapsed: slot.collapsed, anchor: .before(others[slot.index]))
        }
        // With no row in sight to go by, the item joins the group as the eye button would have it.
        guard let lastShown = others.last else { return .standard(collapsed: slot.collapsed) }
        let group = keys(collapsed: slot.collapsed).filter { $0 != key }
        let following = group.drop { $0 != lastShown }.dropFirst().first
        return MovePlacement(collapsed: slot.collapsed, anchor: following.map(MoveAnchor.before) ?? .end)
    }
}

/// The two columns of rows as a dragged row finds them: shown items on the left, hidden ones on the right.
/// Coordinates start at the top left of the first rows and grow downwards.
public struct DropColumns: Equatable, Sendable {
    /// The width of both columns together.
    public let width: CGFloat
    /// How far above the rows, over the headings, a row still counts as over its column.
    public let headingHeight: CGFloat
    /// The heights of each column's rows from the top, without the dragged row.
    public let visibleHeights: [CGFloat]
    public let hiddenHeights: [CGFloat]

    public init(width: CGFloat, headingHeight: CGFloat, visibleHeights: [CGFloat], hiddenHeights: [CGFloat]) {
        self.width = width
        self.headingHeight = headingHeight
        self.visibleHeights = visibleHeights
        self.hiddenHeights = hiddenHeights
    }

    /// The slot a dragged row is over: the column its center is beside, at the boundary between rows nearest to its
    /// top. nil when it is over neither column. Judged from the rows without the dragged one, so that the gap
    /// opened for it never changes the answer.
    public func slot(for row: CGRect) -> DropSlot? {
        // As far down as the longer column reaches with the row in it, plus half a row of grace.
        let reach = max(visibleHeights.reduce(0, +), hiddenHeights.reduce(0, +)) + row.height * 1.5
        let isBesideColumns = (0...width).contains(row.midX) && (-headingHeight...reach).contains(row.midY)
        guard isBesideColumns else { return nil }
        let isCollapsed = row.midX > width / 2
        let heights = isCollapsed ? hiddenHeights : visibleHeights
        return DropSlot(collapsed: isCollapsed, index: Self.boundary(nearestTo: row.minY, among: heights))
    }

    /// The number of rows above the boundary nearest to a height.
    private static func boundary(nearestTo y: CGFloat, among heights: [CGFloat]) -> Int {
        var rowTop: CGFloat = 0
        for (index, height) in heights.enumerated() {
            if y < rowTop + height / 2 { return index }
            rowTop += height
        }
        return heights.count
    }
}
