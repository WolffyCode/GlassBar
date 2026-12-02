import AppKit
import SwiftUI

/// A ring fading into the accent that turns while something is being moved.
struct SettingsSpinner: View {
    private static let side: CGFloat = 15

    var body: some View {
        LoopingLayer { layer, bounds, isMoving in
            let ring = CAShapeLayer()
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
            ring.fillColor = nil
            ring.strokeColor = .black
            ring.lineWidth = 2.5
            ring.lineCap = .round
            ring.strokeStart = 0.12
            let sweep = CAGradientLayer()
            sweep.type = .conic
            sweep.frame = bounds
            sweep.startPoint = CGPoint(x: 0.5, y: 0.5)
            sweep.endPoint = CGPoint(x: 1, y: 0.5)
            let accent = NSColor(SettingsTheme.accent)
            sweep.colors = [accent.withAlphaComponent(0).cgColor, accent.cgColor]
            sweep.mask = ring
            layer.addSublayer(sweep)
            guard isMoving else { return }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 0.8
            turn.repeatCount = .infinity
            sweep.add(turn, forKey: "turn")
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityElement()
        .accessibilityLabel("移动中")
    }
}

/// A status light; a ring spreads from it while the status deserves a look.
struct PulseDot: View {
    private static let dotSide: CGFloat = 9
    /// Room for the ring to spread into.
    private static let side: CGFloat = 17

    let color: NSColor
    let isPulsing: Bool

    var body: some View {
        LoopingLayer { layer, bounds, isMoving in
            let inset = (bounds.width - Self.dotSide) / 2
            let dot = CALayer()
            dot.frame = bounds.insetBy(dx: inset, dy: inset)
            dot.cornerRadius = Self.dotSide / 2
            dot.backgroundColor = color.cgColor
            layer.addSublayer(dot)
            guard isPulsing, isMoving else { return }
            let ring = CAShapeLayer()
            ring.frame = bounds
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 0.75, dy: 0.75), transform: nil)
            ring.fillColor = nil
            ring.strokeColor = color.cgColor
            ring.lineWidth = 1.5
            ring.opacity = 0
            layer.addSublayer(ring)
            let spread = CABasicAnimation(keyPath: "transform.scale")
            spread.fromValue = 0.55
            spread.toValue = 1.15
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9
            fade.toValue = 0
            let ping = CAAnimationGroup()
            ping.animations = [spread, fade]
            ping.duration = 1.8
            ping.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ping.repeatCount = .infinity
            ring.add(ping, forKey: "ping")
        }
        .frame(width: Self.side, height: Self.side)
        // A new identity redraws the light when its meaning changes.
        .id("\(color.description) \(isPulsing)")
        .accessibilityHidden(true)
    }
}

/// A band of light running along an edge. It says that work goes on, not how far it is: a move cannot tell.
struct SweepBar: View {
    private static let bandFraction: CGFloat = 0.36

    var body: some View {
        LoopingLayer { layer, bounds, isMoving in
            let band = CAGradientLayer()
            let width = bounds.width * Self.bandFraction
            band.frame = CGRect(x: isMoving ? -width : 0, y: 0, width: isMoving ? width : bounds.width, height: bounds.height)
            band.startPoint = CGPoint(x: 0, y: 0.5)
            band.endPoint = CGPoint(x: 1, y: 0.5)
            band.colors = SettingsTheme.brandStops.map { NSColor($0.color).cgColor }
            band.locations = SettingsTheme.brandStops.map { NSNumber(value: Double($0.location)) }
            layer.addSublayer(band)
            guard isMoving else { return }
            let run = CABasicAnimation(keyPath: "position.x")
            run.fromValue = -width / 2
            run.toValue = bounds.width + width / 2
            run.duration = 1.4
            run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            run.repeatCount = .infinity
            band.add(run, forKey: "run")
        }
        .accessibilityHidden(true)
    }
}

/// Layers whose motion Core Animation runs by itself, so that something turning or pulsing costs the app nothing.
private struct LoopingLayer: NSViewRepresentable {
    /// Fills an empty layer for the given bounds; `isMoving` is false when the user asked for less motion.
    let draw: (_ layer: CALayer, _ bounds: CGRect, _ isMoving: Bool) -> Void

    func makeNSView(context: Context) -> LoopingLayerView {
        LoopingLayerView(draw: draw)
    }

    func updateNSView(_ view: LoopingLayerView, context: Context) {}
}

private final class LoopingLayerView: NSView {
    private let draw: (CALayer, CGRect, Bool) -> Void

    init(draw: @escaping (CALayer, CGRect, Bool) -> Void) {
        self.draw = draw
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        redraw()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redraw()
    }

    /// Core Animation drops a layer's animations while its view has no window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        redraw()
    }

    private func redraw() {
        guard let layer, bounds.width > 0, bounds.height > 0 else { return }
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        let isMoving = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        effectiveAppearance.performAsCurrentDrawingAppearance {
            draw(layer, bounds, isMoving)
        }
    }
}
