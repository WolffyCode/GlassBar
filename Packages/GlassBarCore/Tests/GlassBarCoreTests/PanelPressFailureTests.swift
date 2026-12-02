import XCTest
@testable import GlassBarCore

final class PanelPressFailureTests: XCTestCase {
    private let key = ItemKey(bundleID: "example", slot: 0)

    func testFailureKeepsThePanelWithItsReason() {
        var state = InteractionCoordinator()
        _ = state.send(.toggleClicked, at: 0)
        _ = state.send(.itemPressed(key, .left), at: 1)
        XCTAssertEqual(state.send(.pressFailed(.takeover(.menuBarDidNotAppear)), at: 2), [.endPress, .showPanel])
        XCTAssertEqual(state.phase, .open)
        XCTAssertEqual(state.lastPressFailure?.item, key)
        XCTAssertEqual(state.lastPressFailure?.reason, .takeover(.menuBarDidNotAppear))
        XCTAssertEqual(state.send(.tick, at: 100), [])
        XCTAssertEqual(state.send(.menuClosed, at: 101), [])
    }

    func testDismissingAPanelMenuKeepsThePanelUntilThePointerLeaves() {
        var state = InteractionCoordinator()
        _ = state.send(.toggleClicked, at: 0)
        _ = state.send(.pointerEnteredPanel, at: 0.5)
        _ = state.send(.itemPressed(key, .right), at: 1)
        XCTAssertEqual(state.send(.menuDismissed, at: 2), [.endPress])
        XCTAssertEqual(state.phase, .open)
        _ = state.send(.itemPressed(key, .left), at: 3)
        _ = state.send(.pointerLeftPanel, at: 4)
        XCTAssertEqual(state.send(.menuDismissed, at: 5), [.endPress])
        XCTAssertEqual(state.send(.tick, at: 6), [.hidePanel])
    }

    func testRetryClearsFailureAndActualMenuCloseStillClosesPanel() {
        var state = InteractionCoordinator()
        _ = state.send(.toggleClicked, at: 0)
        _ = state.send(.itemPressed(key, .left), at: 1)
        _ = state.send(.pressFailed(.menuDidNotOpen), at: 2)
        _ = state.send(.itemPressed(key, .left), at: 3)
        XCTAssertNil(state.lastPressFailure)
        XCTAssertEqual(state.send(.menuClosed, at: 4), [.hidePanel, .endPress])
        XCTAssertEqual(state.phase, .closed)
    }

    func testFailureOutsidePressSessionDoesNotReopenPanel() {
        var state = InteractionCoordinator()
        XCTAssertEqual(state.send(.pressFailed(.clickFailed), at: 0), [])
        XCTAssertEqual(state.phase, .closed)
        XCTAssertNil(state.lastPressFailure)
    }
}
