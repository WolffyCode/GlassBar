import XCTest
@testable import GlassBarCore

final class DragRouteTests: XCTestCase {
    /// From a field run: the separator collapsed off screen, the toggle on the main display's 30-point bar.
    private let separator = CGRect(x: -2573, y: 0, width: 3845, height: 30)
    private let toggle = CGRect(x: 1273, y: 0, width: 25, height: 30)
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testHidingLetsGoInsideTheBarAndCancelsWhereTheItemIs() {
        let source = CGRect(x: 1297, y: 0, width: 27, height: 30)
        let route = DragRoute.place(68, from: source, atX: separator.minX, row: separator, screen: screen)
        XCTAssertTrue(route.letsGoOnlyInsideTheBar, "the row's bottom edge, where a drag removed an item, is outside")
        XCTAssertEqual(route.destination, CGPoint(x: -2573, y: 15))
        XCTAssertEqual(route.cancel, CGPoint(x: source.midX, y: 15))
        XCTAssertFalse(route.warpsFirst)
    }

    func testAnOnScreenPlaceIsReachedTheWayShowingIs() {
        let route = DragRoute.place(68, from: CGRect(x: -2600, y: 0, width: 27, height: 30), atX: toggle.maxX, row: toggle, screen: screen)
        XCTAssertEqual(route, DragRoute.show(68, rightOf: toggle))
        XCTAssertTrue(route.letsGoOnlyInsideTheBar)
    }

    func testReorderingAmongHiddenItemsLetsGoInsideTheBar() {
        let route = DragRoute.place(68, from: CGRect(x: -2650, y: 0, width: 27, height: 30), atX: -2600, row: separator, screen: screen)
        XCTAssertTrue(route.letsGoOnlyInsideTheBar)
        XCTAssertEqual(route.cancel, route.destination, "an item off screen cannot be let go where it is")
    }

    func testARowSlidAboveTheDisplayIsNeverReachedWithThePointer() {
        let slidToggle = CGRect(x: 1273, y: -62, width: 25, height: 30)
        let route = DragRoute.place(68, from: CGRect(x: -2600, y: -62, width: 27, height: 30), atX: slidToggle.maxX, row: slidToggle, screen: screen)
        XCTAssertFalse(route.warpsFirst)
        XCTAssertEqual(route.cancel, route.destination)
        XCTAssertTrue(route.letsGoOnlyInsideTheBar)
    }

    func testShowingLetsGoAtTheTogglesEdgeInsideTheBar() {
        let route = DragRoute.show(68, rightOf: toggle)
        XCTAssertTrue(route.letsGoOnlyInsideTheBar)
        XCTAssertEqual(route.release, CGPoint(x: 1298, y: 0))
        XCTAssertEqual(route.cancel, route.release)
        XCTAssertTrue(route.warpsFirst)
    }

    func testRoutesOnALaptopBarAboveTheMainDisplayStayInsideThatBar() {
        let laptopSeparator = CGRect(x: -620, y: -37, width: 3845, height: 33)
        let laptop = CGRect(x: 1920, y: -37, width: 1730, height: 1117)
        let route = DragRoute.place(66, from: CGRect(x: 3223, y: -37, width: 27, height: 33), atX: laptopSeparator.minX,
                                    row: laptopSeparator, screen: laptop)
        XCTAssertTrue(route.letsGoOnlyInsideTheBar)
    }
}
