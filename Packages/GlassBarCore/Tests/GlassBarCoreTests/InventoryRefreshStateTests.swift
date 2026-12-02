import XCTest
@testable import GlassBarCore

final class InventoryRefreshStateTests: XCTestCase {
    func testOrdinaryEventsDoNotStarveDeliveryAndCoalesceFollowup() throws {
        var state = InventoryRefreshState()
        state.request()
        let first = try XCTUnwrap(state.beginRead())
        for _ in 0..<100 { state.request() }
        XCTAssertNil(state.beginRead())
        XCTAssertTrue(state.completeRead(first))
        let followup = try XCTUnwrap(state.beginRead())
        XCTAssertTrue(state.completeRead(followup))
        XCTAssertNil(state.beginRead())
    }

    func testGeometryChangeRejectsOldReadButRetainsFollowup() throws {
        var state = InventoryRefreshState()
        state.request()
        let old = try XCTUnwrap(state.beginRead())
        state.invalidate()
        XCTAssertFalse(state.completeRead(old))
        let fresh = try XCTUnwrap(state.beginRead())
        XCTAssertTrue(state.completeRead(fresh))
    }

    func testRequestDuringFollowupStillDeliversBothSnapshots() throws {
        var state = InventoryRefreshState()
        state.request()
        let first = try XCTUnwrap(state.beginRead())
        state.request()
        XCTAssertTrue(state.completeRead(first))
        let second = try XCTUnwrap(state.beginRead())
        state.request()
        XCTAssertTrue(state.completeRead(second))
        XCTAssertNotNil(state.beginRead())
    }

    func testDuplicateCompletionCannotFinishAnotherRead() throws {
        var state = InventoryRefreshState()
        state.request()
        let first = try XCTUnwrap(state.beginRead())
        state.request()
        XCTAssertTrue(state.completeRead(first))
        let second = try XCTUnwrap(state.beginRead())
        XCTAssertFalse(state.completeRead(first))
        XCTAssertTrue(state.isReading)
        XCTAssertTrue(state.completeRead(second))
    }

    func testAReadThatLosesKnownWindowsIsRepeatedBeforeItReplacesTheOldOne() {
        func inventory(windowID: UInt32?) -> Inventory {
            Inventory(items: [BarItem(id: ItemKey(bundleID: "a", slot: 0), bundleID: "a", appName: "a", title: "",
                                      frame: nil, positionState: .offScreen, windowID: windowID)])
        }
        let identified = inventory(windowID: 7)
        let lost = inventory(windowID: nil)
        var state = InventoryRefreshState()
        for _ in 0..<3 {
            XCTAssertFalse(state.accepts(lost, replacing: identified))
            XCTAssertTrue(state.hasPendingRead)
        }
        XCTAssertTrue(state.accepts(lost, replacing: identified))
        XCTAssertFalse(state.accepts(lost, replacing: identified))
        XCTAssertTrue(state.accepts(identified, replacing: lost))
        XCTAssertTrue(state.accepts(Inventory(items: []), replacing: identified))
    }
}
