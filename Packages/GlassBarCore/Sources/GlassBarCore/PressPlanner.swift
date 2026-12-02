import Foundation

/// How to bring an item back so its menu can be opened.
public enum PressPlan: Equatable, Sendable {
    /// The item has its place on the menu bar, whether or not the bar is showing right now.
    case pressDirectly
    /// The item is hidden: narrow the separator, then look for the item again and press it.
    case revealEverythingThenFind
}

public enum PressPlanner {
    public static func plan(for item: BarItem) -> PressPlan {
        switch item.positionState {
        case .onScreen, .notDrawn:
            return .pressDirectly
        case .offScreen:
            return .revealEverythingThenFind
        }
    }
}

public enum ItemPressFailure: Error, Equatable, Sendable {
    case identityUnconfirmed, disappeared, insufficientSpace, invalidPosition, clickFailed, menuDidNotOpen, busy
    case popupDidNotOpen, popupNotMovable, popupMovedBack
    case takeover(PointerTakeoverFailure)
    case menuUnavailable(String)
    case menuActionFailed(String)

    public var message: String {
        switch self {
        case .identityUnconfirmed: return "无法确认目标屏幕上的图标身份，未发送事件。"
        case .takeover(let failure): return failure.description
        case .menuUnavailable(let reason): return reason
        case .menuActionFailed(let reason): return reason
        case .disappeared: return "图标已离开菜单栏，请刷新后重试。"
        case .insufficientSpace: return "展开分隔符后仍没有足够空间，请先腾出菜单栏空间。"
        case .invalidPosition: return "无法确认图标位置，未发送点击。"
        case .clickFailed: return "点击未完成，请检查辅助功能权限后重试。"
        case .menuDidNotOpen: return "未检测到图标菜单打开。"
        case .busy: return "另一个图标的点按尚未结束。"
        case .popupDidNotOpen: return "已按下图标，但应用没有打开任何窗口。"
        case .popupNotMovable: return "应用打开的窗口不允许移动，可能显示在屏幕之外。"
        case .popupMovedBack: return "应用不断把打开的窗口移回原处，已停止调整位置。"
        }
    }
}

public struct PanelPressFailure: Equatable, Sendable {
    public let item: ItemKey
    public let reason: ItemPressFailure

    public init(item: ItemKey, reason: ItemPressFailure) {
        self.item = item
        self.reason = reason
    }
}
