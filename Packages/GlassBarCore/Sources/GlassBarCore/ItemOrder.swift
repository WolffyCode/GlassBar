import CoreGraphics

/// Where in its group a moved item goes, in menu bar order from left to right.
public enum MoveAnchor: Hashable, Sendable {
    /// First in the group: for shown items, just right of the toggle.
    case start
    /// Just before this item, which is in the same group.
    case before(ItemKey)
    /// Last in the group: for hidden items, just left of the separator.
    case end
}

/// Where a move puts an item: which group, and where in it.
public struct MovePlacement: Hashable, Sendable {
    public let collapsed: Bool
    public let anchor: MoveAnchor
    /// True when only the group was asked for, so that an item anywhere in it is where it should be. A particular
    /// place stays particular even where it is the one a standard move would take.
    public let isStandard: Bool

    /// A particular place in a group.
    public init(collapsed: Bool, anchor: MoveAnchor) {
        self.init(collapsed: collapsed, anchor: anchor, isStandard: false)
    }

    private init(collapsed: Bool, anchor: MoveAnchor, isStandard: Bool) {
        self.collapsed = collapsed
        self.anchor = anchor
        self.isStandard = isStandard
    }

    /// Where a move goes when only the group is asked for, as the eye button does: hidden items join next to the
    /// separator, shown items next to the toggle, the places nearest to where they come from.
    public static func standard(collapsed: Bool) -> MovePlacement {
        MovePlacement(collapsed: collapsed, anchor: collapsed ? .end : .start, isStandard: true)
    }
}

/// The items of the two groups in menu bar order, from left to right. Hidden items sit left of the separator,
/// shown items right of the toggle; an item between the two belongs to neither.
public struct ItemOrder: Equatable, Sendable {
    public let hidden: [ItemKey]
    public let visible: [ItemKey]

    public init(hidden: [ItemKey], visible: [ItemKey]) {
        self.hidden = hidden
        self.visible = visible
    }

    /// The order the window list shows.
    /// - Parameter frames: Each item's window frame, in the window list's coordinates.
    public static func reading(_ frames: [ItemKey: CGRect], controls: ControlWindows) -> ItemOrder {
        let sorted = frames.sorted { $0.value.minX < $1.value.minX }
        return ItemOrder(hidden: sorted.filter { controls.hasPlaced($0.value, collapsed: true) }.map(\.key),
                         visible: sorted.filter { controls.hasPlaced($0.value, collapsed: false) }.map(\.key))
    }

    /// The order once the item has been moved as asked. An anchor that is not in the target group counts as its end.
    public func applying(_ placement: MovePlacement, to key: ItemKey) -> ItemOrder {
        var hidden = self.hidden.filter { $0 != key }
        var visible = self.visible.filter { $0 != key }
        if placement.collapsed {
            hidden.insert(key, at: Self.index(of: placement.anchor, in: hidden))
        } else {
            visible.insert(key, at: Self.index(of: placement.anchor, in: visible))
        }
        return ItemOrder(hidden: hidden, visible: visible)
    }

    /// Whether the item already sits where the placement asks.
    public func satisfies(_ placement: MovePlacement, for key: ItemKey) -> Bool {
        let group = placement.collapsed ? hidden : visible
        guard let position = group.firstIndex(of: key) else { return false }
        let others = group.filter { $0 != key }
        return position == Self.index(of: placement.anchor, in: others)
    }

    private static func index(of anchor: MoveAnchor, in group: [ItemKey]) -> Int {
        switch anchor {
        case .start: return 0
        case .end: return group.count
        case .before(let other): return group.firstIndex(of: other) ?? group.count
        }
    }
}

/// Where a moved item's window has to be dropped. Dropped with its left edge at the left edge of another
/// item's window, it goes before that item; so it does at the separator's left edge (the end of the hidden
/// group) and at the toggle's right edge (the start of the shown group).
public enum MoveLanding {
    /// The x for the moved item's left edge; nil when the item or a control has no window.
    /// - Parameter frames: Every listed item's window frame, the moved one included.
    public static func x(for placement: MovePlacement, moving key: ItemKey, frames: [ItemKey: CGRect],
                         controls: ControlWindows) -> CGFloat? {
        guard frames[key] != nil else { return nil }
        let order = ItemOrder.reading(frames, controls: controls)
        let group = (placement.collapsed ? order.hidden : order.visible).filter { $0 != key }
        // As in `ItemOrder.applying`, an anchor that is not in the group counts as its end.
        let anchorItem: ItemKey?
        switch placement.anchor {
        case .start: anchorItem = group.first
        case .before(let other): anchorItem = group.contains(other) ? other : nil
        case .end: anchorItem = nil
        }
        if let anchorItem, let frame = frames[anchorItem] {
            return frame.minX
        }
        if placement.collapsed {
            return controls.separator.frame.minX
        }
        let isAtStart = placement.anchor == .start || group.isEmpty
        guard !isAtStart, let last = group.last, let frame = frames[last] else { return controls.toggle.frame.maxX }
        return frame.maxX
    }
}
