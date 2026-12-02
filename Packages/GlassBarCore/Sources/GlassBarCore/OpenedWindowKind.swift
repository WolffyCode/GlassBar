import CoreGraphics

/// What a click on a status item opened, judged from the window list and Accessibility.
public enum OpenedWindowKind: Equatable, Sendable {
    /// The app's own main window: it stays where the app put it, and the app is brought to the front so that the
    /// user sees it.
    case main
    /// A panel or popover of the item's, to be put under the panel icon.
    case popup
    /// A menu, which only the app itself can move.
    case menu

    /// Menus float at this window level and above.
    public static let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
    private static let normalLevel = Int(CGWindowLevelForKey(.normalWindow))

    /// - Parameters:
    ///   - level: The window's level in the window list.
    ///   - subrole: Its Accessibility subrole; nil when the app does not describe the window to Accessibility at
    ///     all, as WeChat does with its main window.
    public init(level: Int, subrole: String?, standardSubrole: String) {
        if level >= Self.menuLevel {
            self = .menu
        } else if subrole == standardSubrole || (subrole == nil && level == Self.normalLevel) {
            self = .main
        } else {
            self = .popup
        }
    }
}
