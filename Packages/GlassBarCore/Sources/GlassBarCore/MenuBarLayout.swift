import Foundation

public enum ItemActivity: Equatable, Sendable {
    case idle, moving
    case failed(MoveFailure)
    case unavailable(String)
}
public struct ItemManagementState: Equatable, Sendable {
    /// Where the item is now; nil when that cannot be confirmed.
    public let isCollapsed: Bool?
    /// `.moving` while a move of the item waits or runs; `pendingMove` tells which, and where it is headed.
    public let activity: ItemActivity
    public let pendingMove: PendingMove?
    public init(isCollapsed: Bool?, activity: ItemActivity, pendingMove: PendingMove? = nil) {
        self.isCollapsed = isCollapsed
        self.activity = activity
        self.pendingMove = pendingMove
    }

    /// Where trying again sends the item: where the failed move was headed, group and place. nil when there is
    /// nothing to try again: no failure, or the item's group unknown, or a standard move that the item no longer
    /// needs because it is in that group anyway.
    public var retryPlacement: MovePlacement? {
        guard case .failed(let failure) = activity, let isCollapsed else { return nil }
        let isNeeded = !failure.placement.isStandard || failure.collapsed != isCollapsed
        return isNeeded ? failure.placement : nil
    }

    /// What to ask for to withdraw the item's waiting move: the group it is in, which the queue takes as nothing
    /// left to do. nil when no move waits, or the group is unknown.
    public var withdrawalPlacement: MovePlacement? {
        guard pendingMove?.phase == .queued, let isCollapsed else { return nil }
        return .standard(collapsed: isCollapsed)
    }
}
public enum PanelContentState: Equatable, Sendable {
    case ready
    case empty
    case unavailable(String)
    public var message: String? {
        switch self {
        case .ready: return nil
        case .empty: return "还没有收起的图标。可在设置中勾选，或按住 ⌘ 将图标拖到 GlassBar 左边。"
        case .unavailable(let reason): return reason
        }
    }
}
public struct MenuBarLayout: Sendable, Equatable {
    public let hidden: [BarItem]
    public let visible: [BarItem]
    public let unresolved: [BarItem]
    public let requiresCollection: [ItemKey]
    public let contentState: PanelContentState

    public static func resolve(_ inventory: Inventory, toggle: CGRect?, separator: CGRect?) -> MenuBarLayout {
        guard let toggle, let separator, ControlWindows.areInOrder(separator: separator, toggle: toggle) else {
            return MenuBarLayout(hidden: [], visible: [], unresolved: inventory.items, requiresCollection: [], contentState: .unavailable("无法确认本屏开关和分隔符位置，尚不能判断收起状态。"))
        }
        var hidden: [BarItem] = []
        var visible: [BarItem] = []
        var unresolved: [BarItem] = []
        var gap: [ItemKey] = []
        for item in inventory.items {
            guard item.windowID != nil, let frame = item.frame else { unresolved.append(item); continue }
            let leftOfToggle = frame.maxX <= toggle.minX
            let leftOfSeparator = frame.maxX <= separator.minX
            if leftOfToggle && leftOfSeparator {
                hidden.append(item)
            } else {
                visible.append(item)
                if leftOfToggle { gap.append(item.id) }
            }
        }
        // Both groups in menu bar order, from left to right, as the panel shows the hidden ones.
        hidden.sort { ($0.frame?.minX ?? 0) < ($1.frame?.minX ?? 0) }
        visible.sort { ($0.frame?.minX ?? 0) < ($1.frame?.minX ?? 0) }
        let identified = Set(hidden.compactMap(\.windowID))
        let unidentified = inventory.windows.filter { $0.frame.maxX <= separator.minX && !identified.contains($0.id) }
        let state: PanelContentState
        if !unidentified.isEmpty { state = .unavailable("有 \(unidentified.count) 个收起的窗口无法确认归属，未生成可点击的图标。") }
        else { state = hidden.isEmpty ? .empty : .ready }
        return MenuBarLayout(hidden: hidden, visible: visible, unresolved: unresolved, requiresCollection: gap, contentState: state)
    }
}
