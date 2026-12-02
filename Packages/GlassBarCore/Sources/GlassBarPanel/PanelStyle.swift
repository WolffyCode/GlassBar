import CoreGraphics
import GlassBarCore

/// Sizes that shape the panel.
public struct PanelStyle: Equatable {
    public var metrics: PanelMetrics = .default
    public let padding: CGFloat = 10
    public let cornerRadius: CGFloat = 14
    /// How far an icon's highlight reaches past the icon on each side.
    let highlightOutset: CGFloat = 4
    /// The width at which the guidance shown in place of the icons wraps.
    let guidanceWidthLimit: CGFloat = 240
    public var highlightEnabled = true

    public init() {}

    var iconSize: CGFloat { metrics.iconSize }
    var iconGap: CGFloat { metrics.iconGap }
    /// Concentric with the panel's own corners.
    var highlightCornerRadius: CGFloat { cornerRadius - (padding - highlightOutset) }

    /// The room a row of icons takes; nothing for no icons.
    public func iconRowSize(count: Int) -> CGSize {
        guard count > 0 else { return .zero }
        let width = CGFloat(count) * metrics.iconSize + CGFloat(count - 1) * metrics.iconGap
        return CGSize(width: width, height: metrics.iconSize)
    }

    /// The panel's size around its content.
    public func size(forContentSize content: CGSize) -> CGSize {
        CGSize(width: content.width + padding * 2, height: content.height + padding * 2)
    }
}
