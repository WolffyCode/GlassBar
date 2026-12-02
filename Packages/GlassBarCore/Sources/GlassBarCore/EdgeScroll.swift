import CoreGraphics

/// How a scroll view follows something carried to its top or bottom edge: not at all away from both, faster the
/// deeper into the margin along one, and at full speed on the edge and beyond it.
public struct EdgeScroll: Sendable {
    public let margin: CGFloat
    /// In points per second.
    public let fullSpeed: CGFloat

    public init(margin: CGFloat, fullSpeed: CGFloat) {
        self.margin = margin
        self.fullSpeed = fullSpeed
    }

    /// The speed to scroll at, downwards positive, for a pointer in the viewport's coordinates, which grow
    /// downwards. A pointer left or right of the viewport scrolls nothing.
    public func speed(for pointer: CGPoint, over viewport: CGRect) -> CGFloat {
        guard (viewport.minX...viewport.maxX).contains(pointer.x) else { return 0 }
        let depthAtTop = viewport.minY + margin - pointer.y
        if depthAtTop > 0 {
            return -fullSpeed * min(1, depthAtTop / margin)
        }
        let depthAtBottom = pointer.y - (viewport.maxY - margin)
        guard depthAtBottom > 0 else { return 0 }
        return fullSpeed * min(1, depthAtBottom / margin)
    }
}
