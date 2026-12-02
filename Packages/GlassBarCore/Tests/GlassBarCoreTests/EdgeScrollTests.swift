import XCTest
@testable import GlassBarCore

final class EdgeScrollTests: XCTestCase {
    private let edgeScroll = EdgeScroll(margin: 40, fullSpeed: 600)
    private let viewport = CGRect(x: 200, y: 36, width: 600, height: 500)

    private func speed(x: CGFloat = 400, y: CGFloat) -> CGFloat {
        edgeScroll.speed(for: CGPoint(x: x, y: y), over: viewport)
    }

    func testNothingScrollsAwayFromTheEdges() {
        XCTAssertEqual(speed(y: 76), 0)
        XCTAssertEqual(speed(y: 300), 0)
        XCTAssertEqual(speed(y: 496), 0)
    }

    func testScrollingQuickensTowardsAnEdge() {
        XCTAssertEqual(speed(y: 56), -300, "half way into the top margin, upwards")
        XCTAssertEqual(speed(y: 516), 300, "half way into the bottom margin, downwards")
    }

    func testBeyondAnEdgeScrollingStaysAtFullSpeed() {
        XCTAssertEqual(speed(y: 36), -600)
        XCTAssertEqual(speed(y: -80), -600)
        XCTAssertEqual(speed(y: 536), 600)
        XCTAssertEqual(speed(y: 900), 600)
    }

    func testAPointerBesideTheViewportScrollsNothing() {
        XCTAssertEqual(speed(x: 100, y: 900), 0, "over the sidebar")
        XCTAssertEqual(speed(x: 801, y: 36), 0)
    }
}
