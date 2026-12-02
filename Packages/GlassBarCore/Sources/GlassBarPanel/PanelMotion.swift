import AppKit

/// How things move in the panel.
public enum PanelMotion {
    /// The design's easing: quick off the mark with a long settle.
    public static var settle: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
    }

    /// With "reduce motion" on, things only fade: nothing slides, grows or lifts.
    public static var isReduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

extension NSView {
    var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}
