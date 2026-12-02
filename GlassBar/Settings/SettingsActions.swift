import GlassBarCore

struct SettingsActions {
    /// Moves an item into a group at the group's standard place: hidden next to the separator, shown next to the
    /// toggle. What the eye button does.
    var setCollapsed: (Bool, ItemKey) -> Void
    /// Moves an item to a place in a group: before another item, or at the group's start or end. Within the item's
    /// own group this reorders the menu bar. A later request for the same item replaces one still waiting.
    var move: (ItemKey, MovePlacement) -> Void
    /// Withdraws the moves that have not started yet.
    var cancelQueuedMoves: () -> Void
}
