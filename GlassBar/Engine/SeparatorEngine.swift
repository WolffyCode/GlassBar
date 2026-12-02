import AppKit
import GlassBarCore

/// Owns the two status items GlassBar adds to the menu bar.
///
/// From left to right the bar reads: hidden items, the separator, the toggle, visible items.
/// The separator is created after the toggle so the system places it to the toggle's left;
/// anything created later still lands to the separator's left, which is the hidden zone.
@MainActor
final class SeparatorEngine {
    static let editingLength: CGFloat = 1
    private static let toggleSlot = 0
    private static let separatorSlot = 1
    private let toggle: NSStatusItem
    private let separator: NSStatusItem
    private var widestScreenWidth: CGFloat
    private(set) var collapsedLength: CGFloat
    private var warning: String?
    /// True while the separator is narrower than its collapsed width for an interaction.
    private(set) var isRevealing = true

    var onLayoutChanged: (() -> Void)?
    var onToggleClicked: ((UInt32) -> Void)?
    var selectedDisplayID = CGMainDisplayID()
    var onToggleRightClicked: ((UInt32) -> Void)?

    init() {
        widestScreenWidth = NSScreen.screens.map(\.frame.width).max() ?? 1728
        collapsedLength = SeparatorMath.collapsedLength(widestScreenWidth: widestScreenWidth)

        toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        separator = NSStatusBar.system.statusItem(withLength: 0)

        toggle.autosaveName = "GlassBarToggle"
        separator.autosaveName = "GlassBarSeparator"

        if let button = toggle.button {
            let icon = NSImage(resource: .menuBarIcon)
            icon.accessibilityDescription = "GlassBar"
            button.image = icon
            button.imagePosition = .imageOnly
            button.toolTip = "GlassBar"
            button.font = NSFont.menuBarFont(ofSize: 0)
            button.target = self
            button.action = #selector(toggleClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    /// What AppKit reports for GlassBar's own two items, to be identified like any other app's.
    var controlItems: ControlItems? {
        guard let toggleObservation = Self.observation(of: toggle, slot: Self.toggleSlot),
              let separatorObservation = Self.observation(of: separator, slot: Self.separatorSlot) else { return nil }
        return ControlItems(toggle: toggleObservation, separator: separatorObservation)
    }

    private static func observation(of item: NSStatusItem, slot: Int) -> AXStatusItem? {
        guard let button = item.button, let window = button.window else { return nil }
        let key = ItemKey(bundleID: Bundle.main.bundleIdentifier ?? "GlassBar", slot: slot)
        return AXStatusItem(id: key, frame: window.frame, instanceID: String(describing: ObjectIdentifier(button)))
    }

    /// The length AppKit currently reports for the separator item.
    var separatorLength: CGFloat {
        separator.length
    }

    func collapse() {
        isRevealing = false
        setSeparatorLength(collapsedLength)
    }

    /// Narrows the separator so items to its left move right. Values are clamped to the valid range.
    func reveal(length: CGFloat) {
        let clamped = min(max(0, length), collapsedLength)
        isRevealing = clamped < collapsedLength
        setSeparatorLength(clamped)
    }

    /// A warning dims the toggle and explains itself on hover. The icon stays, so that the menu bar does not
    /// jump to an alarm over something the panel or the settings window already say.
    func setWarning(_ message: String?) {
        // Touching the button again redraws the menu bar item, which shows as a blink.
        guard message != warning else { return }
        warning = message
        toggle.button?.appearsDisabled = message != nil
        toggle.button?.toolTip = message ?? "GlassBar"
        toggle.button?.setAccessibilityHelp(message)
    }

    /// Pops up a menu under the toggle. Blocks until the menu closes.
    func showMenu(_ menu: NSMenu) {
        toggle.popUpMenu(menu)
    }

    private func setSeparatorLength(_ length: CGFloat) {
        // The system throws for anything above its limit; never let that reach AppKit.
        let clamped = min(max(0, length), SeparatorMath.systemLimit)
        guard separator.length != clamped else { return }
        separator.length = clamped
        onLayoutChanged?()
    }

    @objc private func toggleClicked() {
        // Moving the toggle back into place sends GlassBar's own events to it; they are not the user's click.
        guard NSApp.currentEvent?.cgEvent?.getIntegerValueField(.eventSourceUserData) != InputOperations.eventTag else { return }
        let point = NSEvent.mouseLocation
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              let number = screen.deviceDescription[key] as? NSNumber else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            onToggleRightClicked?(number.uint32Value)
        } else {
            onToggleClicked?(number.uint32Value)
        }
    }

    @objc private func screensChanged() {
        widestScreenWidth = NSScreen.screens.map(\.frame.width).max() ?? widestScreenWidth
        collapsedLength = SeparatorMath.collapsedLength(widestScreenWidth: widestScreenWidth)
        if !isRevealing {
            setSeparatorLength(collapsedLength)
        }
    }
}
