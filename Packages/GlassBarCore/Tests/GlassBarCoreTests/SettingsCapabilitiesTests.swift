import XCTest
@testable import GlassBarCore

final class SettingsCapabilitiesTests: XCTestCase {
    func testThePanelStaysWhileTheItemIsOpenAndASecondClickOnItClosesIt() {
        var coordinator = InteractionCoordinator()
        let key = ItemKey(bundleID: "example", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.pointerEnteredPanel, at: 0.5)
        XCTAssertEqual(coordinator.send(.itemPressed(key, .left), at: 1), [.pressItem(key, .left)])
        XCTAssertEqual(coordinator.send(.tick, at: 10), [])
        XCTAssertEqual(coordinator.send(.itemPressed(key, .left), at: 11), [.dismissPress])
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 12), [.endPress])
        XCTAssertEqual(coordinator.phase, .open)
    }

    func testAnotherIconSwitchesOverInOneClickAndItsOwnEndCounts() {
        var coordinator = InteractionCoordinator()
        let first = ItemKey(bundleID: "first", slot: 0)
        let second = ItemKey(bundleID: "second", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.pointerEnteredPanel, at: 0.5)
        _ = coordinator.send(.itemPressed(first, .left), at: 1)
        XCTAssertEqual(coordinator.send(.itemPressed(second, .right), at: 2), [.pressItem(second, .right)])
        XCTAssertEqual(coordinator.phase, .menuOpen(second))
        XCTAssertEqual(coordinator.send(.itemPressed(second, .left), at: 3), [.dismissPress])
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 4), [.endPress])
        XCTAssertEqual(coordinator.phase, .open)
    }

    func testSwitchingForgetsAnOutsideClickMadeForThePreviousIcon() {
        var coordinator = InteractionCoordinator()
        let first = ItemKey(bundleID: "first", slot: 0)
        let second = ItemKey(bundleID: "second", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.pointerEnteredPanel, at: 0.5)
        _ = coordinator.send(.itemPressed(first, .left), at: 1)
        _ = coordinator.send(.clickedOutside, at: 2)
        _ = coordinator.send(.itemPressed(second, .left), at: 3)
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 4), [.endPress], "the panel stays for the new icon")
    }

    func testAClickOutsideAnOpenItemClosesItAndThenThePanel() {
        var coordinator = InteractionCoordinator()
        let key = ItemKey(bundleID: "example", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.itemPressed(key, .left), at: 1)
        XCTAssertEqual(coordinator.send(.pointerLeftPanel, at: 2), [])
        XCTAssertEqual(coordinator.send(.clickedOutside, at: 3), [.dismissPress])
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 4), [.hidePanel, .endPress])
        XCTAssertEqual(coordinator.phase, .closed)
    }

    func testTheToggleClosesAnOpenItemAndThePanel() {
        var coordinator = InteractionCoordinator()
        let key = ItemKey(bundleID: "example", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.pointerEnteredPanel, at: 0.5)
        _ = coordinator.send(.itemPressed(key, .left), at: 1)
        XCTAssertEqual(coordinator.send(.toggleClicked, at: 2), [.dismissPress])
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 3), [.hidePanel, .endPress])
    }

    func testAnItemThatClosesOnItsOwnClosesThePanel() {
        var coordinator = InteractionCoordinator()
        let key = ItemKey(bundleID: "example", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.itemPressed(key, .left), at: 1)
        XCTAssertEqual(coordinator.send(.menuClosed, at: 5), [.hidePanel, .endPress])
    }

    func testAnOutsideClickDoesNotLingerIntoTheNextPress() {
        var coordinator = InteractionCoordinator()
        let key = ItemKey(bundleID: "example", slot: 0)
        _ = coordinator.send(.toggleClicked, at: 0)
        _ = coordinator.send(.pointerEnteredPanel, at: 0.5)
        _ = coordinator.send(.itemPressed(key, .left), at: 1)
        _ = coordinator.send(.clickedOutside, at: 2)
        _ = coordinator.send(.pressFailed(.popupNotMovable), at: 3)
        _ = coordinator.send(.itemPressed(key, .left), at: 4)
        XCTAssertEqual(coordinator.send(.menuDismissed, at: 5), [.endPress])
    }

    func testUnavailableEngineNeverHidesItems() {
        XCTAssertEqual(RuntimeState.evaluate(isEnabled: true, isTrusted: true, hasInventory: true, isEngineSupported: false), .unsupportedSystem)
    }
}
