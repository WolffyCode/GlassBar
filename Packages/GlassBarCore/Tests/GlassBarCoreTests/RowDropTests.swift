import XCTest
@testable import GlassBarCore

final class RowDropTests: XCTestCase {
    private let magnet = ItemKey(bundleID: "magnet", slot: 0)
    private let iCopy = ItemKey(bundleID: "icopy", slot: 0)
    private let uu = ItemKey(bundleID: "uu", slot: 0)
    private let wps = ItemKey(bundleID: "wps", slot: 0)
    private let tailscale = ItemKey(bundleID: "tailscale", slot: 0)

    private var order: ItemOrder {
        ItemOrder(hidden: [magnet, iCopy], visible: [uu, wps, tailscale])
    }

    private func slot(_ collapsed: Bool, _ index: Int) -> DropSlot {
        DropSlot(collapsed: collapsed, index: index)
    }

    private func place(_ collapsed: Bool, _ anchor: MoveAnchor) -> MovePlacement {
        MovePlacement(collapsed: collapsed, anchor: anchor)
    }

    func testARowPutBackWhereItWasAsksForNothing() {
        XCTAssertEqual(order.slot(of: wps), slot(false, 1))
        XCTAssertNil(order.placement(dropping: wps, on: slot(false, 1), among: order))
    }

    func testARowDroppedAboveAnotherGoesBeforeIt() {
        XCTAssertEqual(order.placement(dropping: tailscale, on: slot(false, 0), among: order), place(false, .before(uu)))
        XCTAssertEqual(order.placement(dropping: wps, on: slot(true, 1), among: order), place(true, .before(iCopy)))
    }

    func testARowDroppedBelowTheLastOneGoesToTheEnd() {
        XCTAssertEqual(order.placement(dropping: uu, on: slot(false, 2), among: order), place(false, .end))
        XCTAssertEqual(order.placement(dropping: magnet, on: slot(true, 1), among: order), place(true, .end),
                       "the end of the item's own group is asked for, not just the group")
        XCTAssertEqual(order.placement(dropping: uu, on: slot(true, 2), among: order), place(true, .end))
    }

    func testEveryDropLeavesTheRowsInTheOrderShownWhileDragging() {
        let all = order.hidden + order.visible
        for key in all {
            for isCollapsed in [false, true] {
                let others = order.keys(collapsed: isCollapsed).filter { $0 != key }
                for index in 0...others.count {
                    var expected = others
                    expected.insert(key, at: index)
                    let placement = order.placement(dropping: key, on: slot(isCollapsed, index), among: order)
                    let result = placement.map { order.applying($0, to: key) } ?? order
                    XCTAssertEqual(result.keys(collapsed: isCollapsed), expected, "\(key.bundleID) to \(isCollapsed) \(index)")
                }
            }
        }
    }

    func testASearchedRowGoesBeforeTheRowItIsDroppedAbove() {
        let shown = order.filter { [uu, tailscale].contains($0) }
        XCTAssertEqual(shown, ItemOrder(hidden: [], visible: [uu, tailscale]))
        XCTAssertEqual(order.placement(dropping: tailscale, on: slot(false, 0), among: shown), place(false, .before(uu)))
    }

    func testASearchedRowDroppedBelowTheLastMatchFollowsItDirectly() {
        let shown = order.filter { [magnet, uu].contains($0) }
        XCTAssertEqual(order.placement(dropping: magnet, on: slot(false, 1), among: shown), place(false, .before(wps)),
                       "after the last match, not after the rows out of sight")
        XCTAssertEqual(order.placement(dropping: uu, on: slot(true, 1), among: shown), place(true, .before(iCopy)))
    }

    func testASearchedRowPutBackDoesNotJumpOverRowsOutOfSight() {
        let shown = order.filter { [uu, tailscale].contains($0) }
        XCTAssertNil(order.placement(dropping: uu, on: slot(false, 0), among: shown))
    }

    func testAColumnWithNothingInSightTakesTheRowAtItsStandardPlace() {
        let shown = order.filter { $0 == uu }
        XCTAssertEqual(order.placement(dropping: uu, on: slot(true, 0), among: shown), .standard(collapsed: true))
    }
}

final class DropColumnsTests: XCTestCase {
    /// Two columns 200 wide each; three rows on the left, the second taller, and one on the right.
    private let columns = DropColumns(width: 400, headingHeight: 28, visibleHeights: [44, 60, 44], hiddenHeights: [44])

    private func row(centerX: CGFloat, top: CGFloat) -> CGRect {
        CGRect(x: centerX - 100, y: top, width: 200, height: 44)
    }

    func testTheSlotIsTheBoundaryNearestToTheRowsTop() {
        XCTAssertEqual(columns.slot(for: row(centerX: 100, top: 21)), DropSlot(collapsed: false, index: 0))
        XCTAssertEqual(columns.slot(for: row(centerX: 100, top: 23)), DropSlot(collapsed: false, index: 1))
        XCTAssertEqual(columns.slot(for: row(centerX: 100, top: 73)), DropSlot(collapsed: false, index: 1))
        XCTAssertEqual(columns.slot(for: row(centerX: 100, top: 75)), DropSlot(collapsed: false, index: 2))
        XCTAssertEqual(columns.slot(for: row(centerX: 100, top: 130)), DropSlot(collapsed: false, index: 3))
    }

    func testTheRowsCenterPicksTheColumn() {
        XCTAssertEqual(columns.slot(for: row(centerX: 199, top: 0))?.collapsed, false)
        XCTAssertEqual(columns.slot(for: row(centerX: 201, top: 0))?.collapsed, true)
    }

    func testBelowAShortColumnIsStillItsEndAsFarAsTheLongerOneReaches() {
        XCTAssertEqual(columns.slot(for: row(centerX: 300, top: 150)), DropSlot(collapsed: true, index: 1))
    }

    func testARowAwayFromTheColumnsHasNoSlot() {
        XCTAssertNil(columns.slot(for: row(centerX: -1, top: 0)), "left of them, over the sidebar")
        XCTAssertNil(columns.slot(for: row(centerX: 401, top: 0)))
        XCTAssertNil(columns.slot(for: row(centerX: 100, top: -51)), "above the headings")
        XCTAssertNil(columns.slot(for: row(centerX: 100, top: 193)), "below the longer column")
        XCTAssertNotNil(columns.slot(for: row(centerX: 100, top: -49)))
        XCTAssertNotNil(columns.slot(for: row(centerX: 100, top: 191)))
    }
}
