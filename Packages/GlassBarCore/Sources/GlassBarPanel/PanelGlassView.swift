import AppKit
import GlassBarCore

/// A piece of the panel's glass: the system material, the design's highlights on it, and the content on top.
public final class PanelGlassView: NSView {
    public let content: NSView
    public var material: GlassMaterial = .standard {
        didSet { applyMaterial() }
    }

    /// The glass view on macOS 26 and later.
    private var glass: NSView?

    /// - Parameter fallbackBlending: What the material of macOS 15 blurs; the glass of macOS 26 decides itself.
    public init(content: NSView, cornerRadius: CGFloat, fallbackBlending: NSVisualEffectView.BlendingMode = .behindWindow) {
        self.content = content
        super.init(frame: .zero)
        let surface = NSView()
        surface.addPinnedSubview(PanelChromeView(cornerRadius: cornerRadius))
        surface.addPinnedSubview(content)

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.contentView = surface
            addPinnedSubview(glass)
            self.glass = glass
        } else {
            // macOS 15 has no glass view; a blurred rounded rectangle comes closest.
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.state = .active
            effect.blendingMode = fallbackBlending
            effect.maskImage = Self.roundedMask(cornerRadius: cornerRadius)
            effect.addPinnedSubview(surface)
            addPinnedSubview(effect)
        }
        applyMaterial()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func applyMaterial() {
        guard #available(macOS 26.0, *), let glass = glass as? NSGlassEffectView else { return }
        switch material {
        case .clear:
            glass.style = .clear
            glass.tintColor = nil
        case .standard:
            glass.style = .regular
            glass.tintColor = nil
        case .rich:
            glass.style = .regular
            glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.4)
        }
    }

    /// A rounded-rectangle mask for the macOS 15 fallback. Only the one-point middle stretches, so the corners keep their radius.
    private static func roundedMask(cornerRadius: CGFloat) -> NSImage {
        let side = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }
}

/// The light on the glass in the design: a bright rim that is brightest along the top, a slanting sheen and a
/// faint glow rising from the bottom edge. It never takes a click.
final class PanelChromeView: NSView {
    /// The system glass has a sheen of its own, so the design's is laid over it more thinly.
    private static let sheenStrength: CGFloat = 0.6
    /// The sheen's bands lean this far from the horizontal, as the design's 112° gradient does.
    private static let sheenSlant: CGFloat = 68 * .pi / 180
    private static let glowHeight: CGFloat = 9
    private static let rimWidth: CGFloat = 1

    private let sheen = CAGradientLayer()
    private let glow = CAGradientLayer()
    private let rim = CAGradientLayer()
    private let rimMask = CALayer()

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        sheen.locations = [0, 0.36, 0.56, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0)
        glow.endPoint = CGPoint(x: 0.5, y: 1)
        rim.startPoint = CGPoint(x: 0.5, y: 1)
        rim.endPoint = CGPoint(x: 0.5, y: 0)
        rim.locations = [0, 0.3, 1]
        rimMask.cornerRadius = cornerRadius
        rimMask.cornerCurve = .continuous
        rimMask.borderWidth = Self.rimWidth
        rimMask.borderColor = .black
        rim.mask = rimMask
        for light in [sheen, glow, rim] {
            layer?.addSublayer(light)
        }
        applyColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        // The light has to stay on the edges while the window resizes, not trail after them.
        CATransaction.setDisableActions(true)
        sheen.frame = bounds
        // Gradient points are fractions of the layer, so the slant depends on its shape.
        let drop = bounds.height / (bounds.width * tan(Self.sheenSlant))
        sheen.startPoint = CGPoint(x: 0, y: 0.5 + drop / 2)
        sheen.endPoint = CGPoint(x: 1, y: 0.5 - drop / 2)
        glow.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.glowHeight)
        rim.frame = bounds
        rimMask.frame = bounds
        CATransaction.commit()
    }

    private func applyColors() {
        let isDark = isDarkAppearance
        let sheenAlphas: [CGFloat] = isDark ? [0.14, 0.03, 0, 0.07] : [0.36, 0.1, 0, 0.18]
        sheen.colors = sheenAlphas.map { Self.white($0 * Self.sheenStrength) }
        let glowAlpha: CGFloat = isDark ? 0.05 : 0.22
        glow.colors = [Self.white(glowAlpha * Self.sheenStrength), Self.white(0)]
        let rimAlphas: [CGFloat] = isDark ? [0.34, 0.18, 0.18] : [0.95, 0.6, 0.6]
        rim.colors = rimAlphas.map(Self.white)
    }

    private static func white(_ alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha)
    }
}

extension NSView {
    /// Adds a subview that always covers this view.
    func addPinnedSubview(_ subview: NSView) {
        addSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            subview.leadingAnchor.constraint(equalTo: leadingAnchor),
            subview.trailingAnchor.constraint(equalTo: trailingAnchor),
            subview.topAnchor.constraint(equalTo: topAnchor),
            subview.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}
