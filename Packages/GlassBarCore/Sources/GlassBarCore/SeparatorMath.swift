import CoreGraphics

/// Pure arithmetic for the width of the separator status item.
public enum SeparatorMath {
    /// The largest length the system accepts. Setting anything larger throws an exception and crashes the app.
    public static let systemLimit: CGFloat = 10000

    private static let minimumCollapsedLength: CGFloat = 500

    /// The width that pushes every item to the separator's left off the widest screen, twice over.
    public static func collapsedLength(widestScreenWidth: CGFloat) -> CGFloat {
        min(max(widestScreenWidth * 2, minimumCollapsedLength), systemLimit)
    }
}
