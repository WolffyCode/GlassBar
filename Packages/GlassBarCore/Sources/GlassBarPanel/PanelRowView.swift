import AppKit
import GlassBarCore

/// One icon in the panel. It lights up and lifts under the pointer, dips when pressed, stays marked while what
/// it opened is up, and reports presses.
final class SlotView: NSView {
    private static let hoverLift: CGFloat = 1
    private static let hoverScale: CGFloat = 1.07
    private static let pressedScale: CGFloat = 0.88
    private static let hoverDuration: CFTimeInterval = 0.2
    private static let pressDuration: CFTimeInterval = 0.22
    private static let appearDuration: CFTimeInterval = 0.18

    let key: ItemKey
    var onPress: ((ItemMouseButton) -> Void)?
    var highlightEnabled = true {
        didSet { refresh() }
    }
    /// Whether this icon's menu or window is open.
    var isActive = false {
        didSet { refresh() }
    }

    private let highlight = CALayer()
    private let icon = CALayer()
    private let missingIconName = CATextLayer()
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    init(key: ItemKey, size: CGFloat, highlightOutset: CGFloat, highlightCornerRadius: CGFloat) {
        self.key = key
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        layer?.masksToBounds = false

        highlight.frame = bounds.insetBy(dx: -highlightOutset, dy: -highlightOutset)
        highlight.cornerRadius = highlightCornerRadius
        highlight.cornerCurve = .continuous
        highlight.borderWidth = 0.5
        highlight.opacity = 0
        layer?.addSublayer(highlight)

        icon.frame = bounds
        icon.contentsGravity = .resizeAspect
        icon.shadowOffset = CGSize(width: 0, height: -1)
        icon.shadowRadius = 1.5
        icon.shadowOpacity = 1
        layer?.addSublayer(icon)
        missingIconName.frame = bounds
        missingIconName.alignmentMode = .center
        missingIconName.fontSize = size / 2
        layer?.addSublayer(missingIconName)
        applyColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setImage(_ image: NSImage?, appName: String) {
        icon.contents = image
        missingIconName.string = image == nil ? String(appName.prefix(2)) : nil
        missingIconName.contentsScale = window?.backingScaleFactor ?? 1
    }

    /// Fades in an icon that joins a panel which is already showing.
    func fadeIn() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Self.appearDuration
        layer?.add(fade, forKey: "appear")
    }

    override var acceptsFirstResponder: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refresh()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refresh()
    }

    override func mouseDown(with event: NSEvent) {
        press(.left)
    }

    override func rightMouseDown(with event: NSEvent) {
        press(.right)
    }

    /// Assistive technologies (and UI automation) press the slot through here instead of `mouseDown`.
    override func accessibilityPerformPress() -> Bool {
        press(.left)
        return true
    }

    private func press(_ button: ItemMouseButton) {
        playPress()
        onPress?(button)
    }

    /// A dip that ends by itself: a menu opening on the press may swallow the release of the button.
    private func playPress() {
        guard !PanelMotion.isReduced else { return }
        let restingScale = icon.transform.m11
        let dip = CAKeyframeAnimation(keyPath: "transform.scale")
        dip.values = [restingScale, Self.pressedScale, restingScale]
        dip.keyTimes = [0, 0.35, 1]
        dip.timingFunctions = [CAMediaTimingFunction(name: .easeOut), PanelMotion.settle]
        dip.duration = Self.pressDuration
        icon.add(dip, forKey: "press")
    }

    private func refresh() {
        let isPointedAt = isHovered && highlightEnabled
        let isLifted = isPointedAt && !PanelMotion.isReduced
        let lifted = CATransform3DScale(CATransform3DMakeTranslation(0, Self.hoverLift, 0), Self.hoverScale, Self.hoverScale, 1)
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.hoverDuration)
        CATransaction.setAnimationTimingFunction(PanelMotion.settle)
        applyColors()
        highlight.opacity = isActive || isPointedAt ? 1 : 0
        icon.transform = isLifted ? lifted : CATransform3DIdentity
        CATransaction.commit()
    }

    private func applyColors() {
        let isDark = isDarkAppearance
        let fill: NSColor
        let border: NSColor
        if isActive {
            // Darker in light mode and brighter in dark mode, like a selected menu bar item, so that it reads
            // over any backdrop.
            fill = isDark ? NSColor(white: 1, alpha: 0.24) : NSColor(white: 0, alpha: 0.11)
            border = isDark ? NSColor(white: 1, alpha: 0.22) : NSColor(white: 0, alpha: 0.05)
        } else {
            fill = isDark ? NSColor(white: 1, alpha: 0.13) : NSColor(white: 1, alpha: 0.52)
            // The design's white edge disappears over a white window, so light mode gets a faint dark one.
            border = isDark ? NSColor(white: 1, alpha: 0.22) : NSColor(white: 0, alpha: 0.07)
        }
        highlight.backgroundColor = fill.cgColor
        highlight.borderColor = border.cgColor
        let shadow = isDark ? NSColor(white: 0, alpha: 0.35) : NSColor(srgbRed: 0.08, green: 0.12, blue: 0.24, alpha: 0.2)
        icon.shadowColor = shadow.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            missingIconName.foregroundColor = NSColor.labelColor.cgColor
        }
    }
}

/// What the panel shows: a row of icons, or guidance when there are none.
/// Each icon is its own view bound to its item's key, so a click reports the item whose icon was hit.
public final class PanelRowView: NSView {
    public var onItemPressed: ((ItemKey, ItemMouseButton) -> Void)?
    public var style: PanelStyle {
        didSet {
            guard style != oldValue else { return }
            // Every size depends on the style, so the next content is built from scratch.
            for slot in slots.values { slot.removeFromSuperview() }
            slots = [:]
            content = nil
        }
    }
    /// The item whose menu or window is open; its icon stays marked.
    public var activeItem: ItemKey? {
        didSet {
            for (key, slot) in slots { slot.isActive = key == activeItem }
        }
    }

    public private(set) var content: PanelContent?
    private var slots: [ItemKey: SlotView] = [:]
    private let guidanceView = PanelGuidanceView()

    public init(style: PanelStyle) {
        self.style = style
        super.init(frame: .zero)
        addSubview(guidanceView)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func slot(for key: ItemKey) -> NSView? {
        slots[key]
    }

    /// Shows the content and returns the panel size it needs. Icons that stay keep their views, so they do not blink.
    /// - Parameter image: The picture for an icon; nil shows the start of the app's name instead.
    public func show(_ newContent: PanelContent, image: (PanelContent.Icon) -> NSImage?) -> CGSize {
        let isUpdate = content != nil
        let unchangedIcons = Set((content?.icons ?? []).filter(newContent.icons.contains).map(\.id))
        for (key, slot) in slots where !unchangedIcons.contains(key) {
            slot.removeFromSuperview()
            slots[key] = nil
        }
        for icon in newContent.icons where slots[icon.id] == nil {
            let slot = makeSlot(for: icon, image: image(icon))
            slots[icon.id] = slot
            addSubview(slot)
            if isUpdate { slot.fadeIn() }
        }
        content = newContent

        guidanceView.isHidden = newContent.guidance == nil
        let contentSize: CGSize
        if let guidance = newContent.guidance {
            contentSize = guidanceView.show(guidance, widthLimit: style.guidanceWidthLimit)
        } else {
            contentSize = style.iconRowSize(count: newContent.icons.count)
        }
        let panelSize = style.size(forContentSize: contentSize)
        frame.size = panelSize
        // Placed now rather than at the next layout pass, so that no click can meet icons where the previous
        // content had them.
        positionSubviews()
        return panelSize
    }

    private func makeSlot(for icon: PanelContent.Icon, image: NSImage?) -> SlotView {
        let slot = SlotView(key: icon.id, size: style.iconSize, highlightOutset: style.highlightOutset,
                            highlightCornerRadius: style.highlightCornerRadius)
        slot.highlightEnabled = style.highlightEnabled
        slot.isActive = icon.id == activeItem
        slot.setImage(image, appName: icon.appName)
        slot.toolTip = icon.appName
        slot.setAccessibilityElement(true)
        slot.setAccessibilityRole(.button)
        slot.setAccessibilityLabel(icon.appName)
        slot.onPress = { [weak self, key = icon.id] button in self?.onItemPressed?(key, button) }
        return slot
    }

    public override func layout() {
        super.layout()
        positionSubviews()
    }

    private func positionSubviews() {
        guidanceView.frame.origin = CGPoint(x: style.padding, y: style.padding)
        let icons = content?.icons ?? []
        // Counted from the right edge: the panel hangs from its right end, so icons that stay do not travel
        // while it changes width.
        for (index, icon) in icons.enumerated() {
            let iconsFromHere = CGFloat(icons.count - index)
            let x = bounds.width - style.padding - iconsFromHere * style.iconSize - (iconsFromHere - 1) * style.iconGap
            slots[icon.id]?.frame.origin = CGPoint(x: x, y: style.padding)
        }
    }
}
