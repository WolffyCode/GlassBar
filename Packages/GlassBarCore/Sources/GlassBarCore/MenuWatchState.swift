import Foundation

/// Decides, from repeated looks at the screen, whether an app's menu has finished.
///
/// After a click the app owns a menu window for as long as the menu is open. The window list is checked
/// a few times a second; a menu that was seen and then vanished counts as closed once it stays gone.
public struct MenuWatchState: Equatable, Sendable {
    /// How many consecutive looks without a menu window mean the menu is closed.
    static let closedAfterEmptyPolls = 3
    /// When no menu ever shows, this long after the click the watch gives up.
    static let givesUpAfter: TimeInterval = 2

    public private(set) var sawMenu = false
    private var emptyPolls = 0

    public init() {}

    /// Records one look. `elapsed` is the time since the click. Returns true once the menu should be
    /// treated as finished, whether it closed or never opened.
    public mutating func poll(menuWindowPresent: Bool, elapsed: TimeInterval) -> Bool {
        if menuWindowPresent {
            sawMenu = true
            emptyPolls = 0
        } else {
            emptyPolls += 1
        }
        if sawMenu { return emptyPolls >= Self.closedAfterEmptyPolls }
        return elapsed >= Self.givesUpAfter
    }
}
