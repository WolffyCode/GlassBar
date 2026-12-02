/// Ordinary requests coalesce behind an active read; geometry or permission changes invalidate it.
public struct InventoryRefreshState: Sendable {
    public struct Ticket: Equatable, Sendable {
        fileprivate let sequence: Int
        fileprivate let generation: Int
    }

    private static let discardLimit = 3
    private var discardedReads = 0
    private var generation = 0
    private var sequence = 0
    private var active: Ticket?
    public private(set) var hasPendingRead = false
    public var isReading: Bool { active != nil }

    public init() {}

    public mutating func request() {
        hasPendingRead = true
    }

    public mutating func invalidate() {
        generation += 1
        request()
    }

    public mutating func beginRead() -> Ticket? {
        guard active == nil, hasPendingRead else { return nil }
        sequence += 1
        let ticket = Ticket(sequence: sequence, generation: generation)
        active = ticket
        hasPendingRead = false
        return ticket
    }

    public func isCurrent(_ ticket: Ticket) -> Bool {
        ticket.generation == generation
    }

    public mutating func completeRead(_ ticket: Ticket) -> Bool {
        guard ticket == active else { return false }
        active = nil
        return isCurrent(ticket)
    }

    /// A read taken while the menu bar is moving loses track of windows. It is read again a few times before
    /// it may replace a better one; a loss that persists is real.
    public mutating func accepts(_ inventory: Inventory, replacing previous: Inventory) -> Bool {
        guard inventory.losesIdentifications(of: previous), discardedReads < Self.discardLimit else {
            discardedReads = 0
            return true
        }
        discardedReads += 1
        request()
        return false
    }
}
