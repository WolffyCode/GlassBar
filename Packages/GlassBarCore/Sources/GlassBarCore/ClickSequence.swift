/// Serializes synthetic clicks while allowing the main run loop to keep processing events.
@MainActor
public final class ClickSequence {
    public enum Pause: Sendable { case beforeDown, beforeUp }
    public private(set) var isRunning = false

    public init() {}

    public func perform(move: () -> Void, down: () -> Void, up: () -> Void,
                        pause: (Pause) async throws -> Void) async throws -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        defer { isRunning = false }
        try Task.checkCancellation()
        move()
        try await pause(.beforeDown)
        try Task.checkCancellation()
        down()
        // A cancellation after mouse-down must still release the physical button state.
        defer { up() }
        try await pause(.beforeUp)
        return true
    }
}
