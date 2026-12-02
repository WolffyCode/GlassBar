/// Tracks the requested visibility, independently of a window's in-flight animation.
public struct PanelVisibility: Sendable {
    public private(set) var isVisible = false
    public var isPresented: Bool { isVisible && !isHiding }
    private var revision = 0
    private var isHiding = false

    public init() {}

    public mutating func show() -> Bool {
        guard !isVisible || isHiding else { return false }
        revision += 1
        isHiding = false
        isVisible = true
        return true
    }

    public mutating func hide() -> Int {
        revision += 1
        isHiding = true
        return revision
    }

    public mutating func completeHide(_ token: Int) -> Bool {
        guard token == revision, isHiding else { return false }
        isHiding = false
        isVisible = false
        return true
    }
}
