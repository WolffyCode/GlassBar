import XCTest
@testable import GlassBarCore

final class PressPlannerTests: XCTestCase {
    private func item(_ state: ItemPositionState, x: CGFloat?) -> BarItem {
        BarItem(
            id: ItemKey(bundleID: "com.example.app", slot: 0),
            bundleID: "com.example.app",
            appName: "Example",
            title: "",
            frame: x.map { CGRect(x: $0, y: 4.5, width: 24, height: 24) },
            positionState: state
        )
    }

    func testAnItemThatIsAlreadyOnScreenIsPressedDirectly() {
        XCTAssertEqual(PressPlanner.plan(for: item(.onScreen, x: 1100)), .pressDirectly)
    }

    func testAnItemPushedOffScreenNeedsAFullRevealAndASearch() {
        // Its Accessibility coordinates may be shifted, so they cannot be trusted for a partial reveal.
        XCTAssertEqual(PressPlanner.plan(for: item(.offScreen, x: -2400)), .revealEverythingThenFind)
    }

    func testAnItemOnAHiddenMenuBarIsPressedOnceTheBarIsSummoned() {
        XCTAssertEqual(PressPlanner.plan(for: item(.notDrawn, x: 827)), .pressDirectly)
    }

    func testAnItemWithNoUsablePositionNeedsAFullRevealAndASearch() {
        XCTAssertEqual(PressPlanner.plan(for: item(.offScreen, x: nil)), .revealEverythingThenFind)
    }
}
