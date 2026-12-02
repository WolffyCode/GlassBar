import Foundation

/// Delays and switches that shape the panel's behaviour.
public struct PanelTimingOptions: Sendable, Equatable {
    public var collapseDelay: TimeInterval
    public var autoCollapse: Bool
    public init(collapseDelay: TimeInterval = 0.35, autoCollapse: Bool = true) {
        self.collapseDelay = collapseDelay
        self.autoCollapse = autoCollapse
    }
}

/// What the rest of the app tells the coordinator.
public enum PanelEvent: Equatable, Sendable {
    case pointerEnteredMenuBar
    case pointerLeftMenuBar
    case pointerEnteredPanel
    case pointerLeftPanel
    case toggleClicked
    case itemPressed(ItemKey, ItemMouseButton)
    case pressFailed(ItemPressFailure)
    /// An item's menu or window has been used and is gone.
    case menuClosed
    /// The menu under a panel icon was closed without choosing anything.
    case menuDismissed
    case clickedOutside
    /// Sent regularly so delays can expire.
    case tick
}

/// What the coordinator wants the rest of the app to do, in order.
public enum PanelCommand: Equatable, Sendable {
    case showPanel
    case hidePanel
    /// Open the item's menu, in the panel or from the menu bar.
    case pressItem(ItemKey, ItemMouseButton)
    /// The menu closed; hide the item again.
    case endPress
    /// Close what the pressed item opened, as a second click on a menu bar item would.
    case dismissPress
}

public enum PanelPhase: Equatable, Sendable {
    case closed
    case open
    case leaving(since: TimeInterval)
    case menuOpen(ItemKey)
}

/// Decides when the panel opens and closes.
///
/// Pure logic: the app feeds it pointer events and ticks with timestamps, and it answers with commands.
public struct InteractionCoordinator: Sendable {
    public var options: PanelTimingOptions
    public private(set) var phase: PanelPhase = .closed
    public private(set) var lastPressFailure: PanelPressFailure?

    private var inMenuBar = false
    private var inPanel = false
    /// Set by a click outside while an item's window is open: once it closes, the panel goes too.
    private var closesPanelAfterPress = false
    private let epsilon: TimeInterval = 1e-9

    public init(options: PanelTimingOptions = PanelTimingOptions()) {
        self.options = options
    }

    public mutating func send(_ event: PanelEvent, at now: TimeInterval) -> [PanelCommand] {
        switch event {
        case .pointerEnteredMenuBar:
            inMenuBar = true
            switch phase {
            case .leaving:
                phase = .open
            default:
                break
            }
            return []

        case .pointerLeftMenuBar:
            inMenuBar = false
            switch phase {
            case .open where !inPanel && options.autoCollapse:
                phase = .leaving(since: now)
            default:
                break
            }
            return []

        case .pointerEnteredPanel:
            inPanel = true
            if case .leaving = phase {
                phase = .open
            }
            return []

        case .pointerLeftPanel:
            inPanel = false
            if case .open = phase, !inMenuBar, options.autoCollapse {
                phase = .leaving(since: now)
            }
            return []

        case .toggleClicked:
            switch phase {
            case .closed, .leaving:
                phase = .open
                return [.showPanel]
            case .open:
                phase = .closed
                lastPressFailure = nil
                return [.hidePanel]
            case .menuOpen:
                closesPanelAfterPress = true
                return [.dismissPress]
            }

        case .itemPressed(let item, let button):
            switch phase {
            case .open:
                lastPressFailure = nil
                closesPanelAfterPress = false
                phase = .menuOpen(item)
                return [.pressItem(item, button)]
            case .menuOpen(let current) where current == item:
                // The same icon again closes what it opened, like a second click in the menu bar; the panel stays.
                return [.dismissPress]
            case .menuOpen:
                // Another icon switches over in one click: opening it closes what the previous one opened.
                lastPressFailure = nil
                closesPanelAfterPress = false
                phase = .menuOpen(item)
                return [.pressItem(item, button)]
            case .closed, .leaving:
                return []
            }

        case .pressFailed(let reason):
            guard case .menuOpen(let item) = phase else { return [] }
            lastPressFailure = PanelPressFailure(item: item, reason: reason)
            phase = .open
            return [.endPress, .showPanel]

        case .menuClosed:
            guard case .menuOpen = phase else { return [] }
            phase = .closed
            return [.hidePanel, .endPress]

        case .menuDismissed:
            guard case .menuOpen = phase else { return [] }
            if closesPanelAfterPress {
                phase = .closed
                return [.hidePanel, .endPress]
            }
            let isPointerAway = !inMenuBar && !inPanel
            phase = isPointerAway && options.autoCollapse ? .leaving(since: now) : .open
            return [.endPress]

        case .clickedOutside:
            switch phase {
            case .open, .leaving:
                phase = .closed
                lastPressFailure = nil
                return [.hidePanel]
            case .menuOpen:
                closesPanelAfterPress = true
                return [.dismissPress]
            case .closed:
                return []
            }

        case .tick:
            switch phase {
            case .leaving(let since) where now - since >= options.collapseDelay - epsilon:
                phase = .closed
                lastPressFailure = nil
                return [.hidePanel]
            default:
                return []
            }
        }
    }
}
