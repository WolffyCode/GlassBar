import XCTest
@testable import GlassBarCore

final class PanelVisibilityTests: XCTestCase {
    func testReopeningInvalidatesOldHideCompletion() {
        var visibility = PanelVisibility()
        XCTAssertTrue(visibility.show())
        let oldHide = visibility.hide()
        XCTAssertTrue(visibility.show())
        XCTAssertFalse(visibility.completeHide(oldHide))
        XCTAssertTrue(visibility.isVisible)
    }

    func testOnlyLatestHideCompletesOnce() {
        var visibility = PanelVisibility()
        _ = visibility.show()
        let first = visibility.hide()
        let second = visibility.hide()
        XCTAssertFalse(visibility.completeHide(first))
        XCTAssertTrue(visibility.completeHide(second))
        XCTAssertFalse(visibility.completeHide(second))
        XCTAssertFalse(visibility.isVisible)
    }
    func testInventoryRefreshDoesNotPresentPanelWhileHiding() {
        var visibility = PanelVisibility()
        _ = visibility.show()
        XCTAssertTrue(visibility.isPresented)
        _ = visibility.hide()
        XCTAssertFalse(visibility.isPresented)
    }
}
