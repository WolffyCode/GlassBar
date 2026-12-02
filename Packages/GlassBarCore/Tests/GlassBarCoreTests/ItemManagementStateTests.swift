import XCTest
@testable import GlassBarCore

final class ItemManagementStateTests: XCTestCase {
    private func failed(isCollapsed: Bool?, headedFor collapsed: Bool) -> ItemManagementState {
        ItemManagementState(isCollapsed: isCollapsed, activity: .failed(MoveFailure(reason: "没有到达", collapsed: collapsed)))
    }

    func testTryingAgainSendsTheItemWhereTheFailedMoveWasHeaded() {
        XCTAssertEqual(failed(isCollapsed: false, headedFor: true).retryPlacement, .standard(collapsed: true))
        XCTAssertEqual(failed(isCollapsed: true, headedFor: false).retryPlacement, .standard(collapsed: false))
    }

    func testThereIsNothingToTryAgainOnceTheItemIsThereOrItsPlaceIsUnknown() {
        XCTAssertNil(failed(isCollapsed: true, headedFor: true).retryPlacement)
        XCTAssertNil(failed(isCollapsed: nil, headedFor: true).retryPlacement)
        XCTAssertNil(ItemManagementState(isCollapsed: false, activity: .idle).retryPlacement)
    }
}

final class RetryPlacementTests: XCTestCase {
    func testAFailedReorderIsTriedAgainAtTheSamePlaceEvenInTheSameGroup() {
        let place = MovePlacement(collapsed: false, anchor: .before(ItemKey(bundleID: "qq", slot: 0)))
        let state = ItemManagementState(isCollapsed: false, activity: .failed(MoveFailure(reason: "没能移动", placement: place)))
        XCTAssertEqual(state.retryPlacement, place)
    }

    func testAFailedDragToTheEndOfTheItemsOwnGroupIsTriedAgain() {
        let place = MovePlacement(collapsed: true, anchor: .end)
        let state = ItemManagementState(isCollapsed: true, activity: .failed(MoveFailure(reason: "没能移动", placement: place)))
        XCTAssertEqual(state.retryPlacement, place)
    }

    func testAFailedStandardMoveIntoTheGroupTheItemIsInHasNothingToRetry() {
        let state = ItemManagementState(isCollapsed: true, activity: .failed(MoveFailure(reason: "没能移动", collapsed: true)))
        XCTAssertNil(state.retryPlacement)
    }
}
