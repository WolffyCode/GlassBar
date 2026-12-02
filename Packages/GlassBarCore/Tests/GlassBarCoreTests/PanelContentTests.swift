import XCTest
@testable import GlassBarCore

final class PanelContentTests: XCTestCase {
    private func item(_ name: String, x: CGFloat, state: ItemPositionState = .offScreen) -> BarItem {
        BarItem(id: ItemKey(bundleID: name, slot: 0), bundleID: name, appName: name, title: "",
                frame: CGRect(x: x, y: 0, width: 24, height: 25), positionState: state, windowID: 1)
    }

    func testMovedOrRedrawnItemsLeaveThePanelUnchanged() {
        let before = PanelContent(items: [item("a", x: -2400), item("b", x: -2370)], emptyMessage: "空", failureMessage: nil)
        let after = PanelContent(items: [item("a", x: 1000, state: .onScreen), item("b", x: 1030, state: .notDrawn)],
                                 emptyMessage: nil, failureMessage: nil)
        XCTAssertEqual(before, after)
        XCTAssertNotEqual(before, PanelContent(items: [item("b", x: -2370), item("a", x: -2400)], emptyMessage: "空", failureMessage: nil))
    }

    func testTheMessageExplainsAnEmptyPanelOrTheLastFailure() {
        XCTAssertEqual(PanelContent(items: [], emptyMessage: "空", failureMessage: nil).message, "空")
        XCTAssertNil(PanelContent(items: [item("a", x: 0)], emptyMessage: "空", failureMessage: nil).message)
        XCTAssertEqual(PanelContent(items: [item("a", x: 0)], emptyMessage: "空", failureMessage: "失败").message, "失败")
    }
}
