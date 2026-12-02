/// Remembers the items whose app opens a right-click menu that Accessibility cannot read, so that once that is
/// confirmed the panel stops opening the menu off screen for nothing. A single unreadable read could be an app
/// that was slow to describe its menu, so it takes two in a row; one readable read clears it. Kept per item
/// instance, so a restarted app or a rebuilt item is tried afresh.
public struct UnreadableMenuMemory: Sendable {
    public static let confirmingReads = 2
    private var unreadableReads: [String: Int] = [:]

    public init() {}

    /// - Parameter instance: The item's instance ID; an item without one is never remembered.
    public mutating func record(isReadable: Bool, instance: String) {
        guard !instance.isEmpty else { return }
        if isReadable {
            unreadableReads[instance] = nil
        } else {
            unreadableReads[instance, default: 0] += 1
        }
    }

    public func isConfirmedUnreadable(_ instance: String) -> Bool {
        unreadableReads[instance, default: 0] >= Self.confirmingReads
    }
}
