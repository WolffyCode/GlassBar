public struct MenuBarDragState: Sendable {
    public enum Result: Equatable, Sendable { case unchanged, moved }
    public private(set) var isEditing = false
    private var hasDragged = false

    public init() {}

    public mutating func begin(commandHeld: Bool, inMenuBar: Bool) -> Bool {
        guard !isEditing, commandHeld, inMenuBar else { return false }
        isEditing = true
        hasDragged = false
        return true
    }

    public mutating func recordMovement() {
        guard isEditing else { return }
        hasDragged = true
    }

    public mutating func end() -> Result? {
        guard isEditing else { return nil }
        isEditing = false
        return hasDragged ? .moved : .unchanged
    }
}

/// Which pointer events GlassBar needs. Every global pointer event wakes the app, so motion is followed only while
/// it matters: with the panel up, to close it once the pointer has left, and during a Command drag in the menu bar,
/// to tell a drag from a click. Presses are always followed; they are rare and start both of those.
public enum PointerInterest {
    public static func followsMotion(panelPhase: PanelPhase, isDraggingInMenuBar: Bool) -> Bool {
        panelPhase != .closed || isDraggingInMenuBar
    }
}
