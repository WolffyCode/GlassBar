import CoreGraphics

public struct InputOperationGate: Sendable {
    private var active: Int?
    private var sequence = 0
    public var isBusy: Bool { active != nil }
    public init() {}
    public mutating func acquire() -> Int? {
        guard active == nil else { return nil }
        sequence += 1
        active = sequence
        return sequence
    }
    public mutating func release(_ token: Int) {
        guard token == active else { return }
        active = nil
    }
}
