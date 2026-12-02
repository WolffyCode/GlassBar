import XCTest
@testable import GlassBarCore

final class SeparatorMathTests: XCTestCase {
    func testCollapsedLengthCoversTwiceTheWidestScreen() {
        XCTAssertEqual(SeparatorMath.collapsedLength(widestScreenWidth: 1728), 3456)
    }

    func testCollapsedLengthNeverExceedsTheSystemLimit() {
        XCTAssertEqual(SeparatorMath.collapsedLength(widestScreenWidth: 8000), 10000)
    }

    func testCollapsedLengthHasAFloor() {
        XCTAssertEqual(SeparatorMath.collapsedLength(widestScreenWidth: 100), 500)
    }
}
