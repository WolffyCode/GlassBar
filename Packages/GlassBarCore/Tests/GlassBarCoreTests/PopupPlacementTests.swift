import XCTest
@testable import GlassBarCore

final class PopupPlacementTests: XCTestCase {
    /// A 1920×1080 primary display with a 30-point menu bar; the panel hangs just below it.
    private let visible = CGRect(x: 0, y: 0, width: 1920, height: 1050)
    private let panel = CGRect(x: 1200, y: 990, width: 200, height: 56)

    private func anchor(iconX: CGFloat) -> PopupAnchor {
        PopupAnchor(icon: CGRect(x: iconX, y: 1002, width: 32, height: 32), panel: panel,
                    visibleFrame: visible, primaryDisplayHeight: 1080)
    }

    func testTheWindowHangsCentredUnderTheIconBelowThePanel() {
        let origin = PopupPlacement.origin(for: CGSize(width: 320, height: 412), under: anchor(iconX: 1300))
        XCTAssertEqual(origin, CGPoint(x: 1156, y: 1080 - (990 - PopupPlacement.gap)))
    }

    func testTheWindowStaysInsideTheRightEdge() {
        let origin = PopupPlacement.origin(for: CGSize(width: 320, height: 412), under: anchor(iconX: 1880))
        XCTAssertEqual(origin.x, 1600)
    }

    func testATallWindowIsLiftedToFitAboveTheDock() {
        let docked = CGRect(x: 0, y: 80, width: 1920, height: 970)
        let tall = PopupAnchor(icon: CGRect(x: 1300, y: 1002, width: 32, height: 32), panel: panel,
                               visibleFrame: docked, primaryDisplayHeight: 1080)
        let origin = PopupPlacement.origin(for: CGSize(width: 320, height: 950), under: tall)
        XCTAssertEqual(1080 - origin.y - 950, 80, "bottom edge on the dock's top")
    }

    func testAWindowTallerThanTheScreenKeepsItsTopVisible() {
        let origin = PopupPlacement.origin(for: CGSize(width: 320, height: 2000), under: anchor(iconX: 1300))
        XCTAssertEqual(origin.y, 1080 - 1050)
    }

    func testPlacementAllowsForWholePointRounding() {
        let origin = CGPoint(x: 653.9, y: 70)
        XCTAssertTrue(PopupPlacement.isPlaced(CGRect(x: 653, y: 70, width: 320, height: 412), at: origin))
        XCTAssertFalse(PopupPlacement.isPlaced(CGRect(x: -2717, y: 36, width: 320, height: 412), at: origin))
    }
}
