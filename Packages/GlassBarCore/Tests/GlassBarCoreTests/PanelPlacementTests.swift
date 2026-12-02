import XCTest
@testable import GlassBarCore

final class PanelPlacementTests: XCTestCase {
    // The built-in display of a 16-inch MacBook: 1728x1117 points, menu bar 33 points, Dock at the bottom.
    private let screen = ScreenGeometry(
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        visibleFrame: CGRect(x: 0, y: 65, width: 1728, height: 1019)
    )
    private let panelSize = CGSize(width: 300, height: 42)

    func testThePanelHangsBelowTheAnchorWithMatchingRightEdges() {
        let anchor = CGRect(x: 1200, y: 1084, width: 35, height: 33)

        let frame = PanelPlacement.frame(anchor: anchor, panelSize: panelSize, lift: 10, screen: screen)

        XCTAssertEqual(frame, CGRect(x: 935, y: 1032, width: 300, height: 42))
    }

    func testThePanelIsKeptInsideTheScreenWhenTheAnchorIsCloseToTheLeftEdge() {
        let anchor = CGRect(x: 10, y: 1084, width: 35, height: 33)

        let frame = PanelPlacement.frame(anchor: anchor, panelSize: panelSize, lift: 10, screen: screen)

        XCTAssertEqual(frame.minX, screen.visibleFrame.minX)
        XCTAssertEqual(frame.maxY, anchor.minY - 10)
    }

    func testWithoutAnAnchorThePanelSitsUnderTheMenuBarAtTheRightEdge() {
        let frame = PanelPlacement.frame(anchor: nil, panelSize: panelSize, lift: 10, screen: screen)

        XCTAssertEqual(frame, CGRect(x: 1428, y: 1032, width: 300, height: 42))
    }
}

final class PointerRegionsTests: XCTestCase {
    private let screens = [
        ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), visibleFrame: CGRect(x: 0, y: 65, width: 1728, height: 1019)),
        ScreenGeometry(frame: CGRect(x: 1728, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(x: 1728, y: 0, width: 1920, height: 1055)),
    ]

    func testPointsInTheTopBandOfAScreenAreOnTheMenuBar() {
        XCTAssertTrue(PointerRegions.isInsideMenuBar(CGPoint(x: 864, y: 1116), screens: screens))
        XCTAssertTrue(PointerRegions.isInsideMenuBar(CGPoint(x: 864, y: 1084), screens: screens))
    }

    func testPointsJustBelowTheMenuBarAreNot() {
        XCTAssertFalse(PointerRegions.isInsideMenuBar(CGPoint(x: 864, y: 1083.9), screens: screens))
    }

    func testPointsOverTheDockAreNot() {
        XCTAssertFalse(PointerRegions.isInsideMenuBar(CGPoint(x: 864, y: 30), screens: screens))
    }

    func testTheSecondScreenHasItsOwnMenuBarBand() {
        XCTAssertTrue(PointerRegions.isInsideMenuBar(CGPoint(x: 2500, y: 1079), screens: screens))
        XCTAssertFalse(PointerRegions.isInsideMenuBar(CGPoint(x: 2500, y: 1050), screens: screens))
    }

    func testAPointOutsideEveryScreenIsNotOnTheMenuBar() {
        XCTAssertFalse(PointerRegions.isInsideMenuBar(CGPoint(x: 5000, y: 5000), screens: screens))
    }

    func testAScreenWithoutAMenuBarNeverMatches() {
        let full = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1000, height: 800), visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 800))

        XCTAssertFalse(PointerRegions.isInsideMenuBar(CGPoint(x: 500, y: 799), screens: [full]))
    }

    func testTheScreenAGivenPointIsOnIsReturned() {
        XCTAssertEqual(PointerRegions.screen(containing: CGPoint(x: 2500, y: 500), screens: screens), screens[1])
        XCTAssertNil(PointerRegions.screen(containing: CGPoint(x: 5000, y: 500), screens: screens))
    }
}
