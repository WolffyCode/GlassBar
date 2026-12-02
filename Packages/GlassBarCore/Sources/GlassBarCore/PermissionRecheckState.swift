import Foundation

/// A notification can precede the trust flag; recheck briefly, then leave no scheduled work.
public struct PermissionRecheckState: Sendable {
    private static let delays: [TimeInterval] = [0.1, 0.3, 1, 2]
    private var nextIndex: Int?

    public init() {}

    public mutating func notificationReceived() {
        nextIndex = 0
    }

    public mutating func cancel() {
        nextIndex = nil
    }

    public mutating func nextDelay() -> TimeInterval? {
        guard let index = nextIndex else { return nil }
        guard index < Self.delays.count else {
            cancel()
            return nil
        }
        nextIndex = index + 1
        return Self.delays[index]
    }
}
