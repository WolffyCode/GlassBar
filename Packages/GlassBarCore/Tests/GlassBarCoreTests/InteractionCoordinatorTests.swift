import XCTest
@testable import GlassBarCore

final class InteractionCoordinatorTests: XCTestCase {
    func testEnteringMenuBarNeverOpensClosedPanel() {
        var state = InteractionCoordinator()
        XCTAssertEqual(state.send(.pointerEnteredMenuBar, at:0), [])
        XCTAssertEqual(state.send(.tick, at:100), [])
        XCTAssertEqual(state.phase,.closed)
    }
    func testClickTogglesAndLeavingStillCollapses() {
        var state = InteractionCoordinator()
        XCTAssertEqual(state.send(.toggleClicked,at:0),[.showPanel])
        XCTAssertEqual(state.send(.toggleClicked,at:1),[.hidePanel])
        _=state.send(.toggleClicked,at:2)
        _=state.send(.pointerLeftMenuBar,at:3)
        XCTAssertEqual(state.send(.tick,at:3.35),[.hidePanel])
    }
    func testReturningCancelsAutoCollapse() {
        var state=InteractionCoordinator()
        _=state.send(.toggleClicked,at:0)
        _=state.send(.pointerLeftMenuBar,at:1)
        _=state.send(.pointerEnteredPanel,at:1.1)
        XCTAssertEqual(state.send(.tick,at:5),[])
        XCTAssertEqual(state.send(.clickedOutside,at:6),[.hidePanel])
    }
    func testDisabledAutoCollapseStillAllowsOutsideClick() {
        var state=InteractionCoordinator(options:PanelTimingOptions(autoCollapse:false))
        _=state.send(.toggleClicked,at:0)
        _=state.send(.pointerLeftMenuBar,at:1)
        XCTAssertEqual(state.send(.tick,at:5),[])
        XCTAssertEqual(state.send(.clickedOutside,at:6),[.hidePanel])
    }
}

final class PointerInterestTests: XCTestCase {
    func testAClosedPanelFollowsNoPointerMotion() {
        XCTAssertFalse(PointerInterest.followsMotion(panelPhase: .closed, isDraggingInMenuBar: false))
    }

    func testAnOpenPanelOrACommandDragFollowsIt() {
        XCTAssertTrue(PointerInterest.followsMotion(panelPhase: .open, isDraggingInMenuBar: false))
        XCTAssertTrue(PointerInterest.followsMotion(panelPhase: .leaving(since: 1), isDraggingInMenuBar: false))
        XCTAssertTrue(PointerInterest.followsMotion(panelPhase: .menuOpen(ItemKey(bundleID: "a", slot: 0)), isDraggingInMenuBar: false))
        XCTAssertTrue(PointerInterest.followsMotion(panelPhase: .closed, isDraggingInMenuBar: true))
    }
}
