import XCTest
@testable import GlassBarCore

final class MenuBarDragTests: XCTestCase {
    func testOnlyCommandPressInMenuBarBeginsEditing() {
        var state = MenuBarDragState()
        XCTAssertFalse(state.begin(commandHeld: false, inMenuBar: true))
        XCTAssertFalse(state.begin(commandHeld: true, inMenuBar: false))
        XCTAssertTrue(state.begin(commandHeld: true, inMenuBar: true))
        XCTAssertFalse(state.begin(commandHeld: true, inMenuBar: true))
        XCTAssertEqual(state.end(), .unchanged)
        XCTAssertNil(state.end())
    }

    func testOnlyActualDraggingRequestsReconciliation() {
        var state = MenuBarDragState()
        _ = state.begin(commandHeld: true, inMenuBar: true)
        state.recordMovement()
        XCTAssertEqual(state.end(), .moved)
        _ = state.begin(commandHeld: true, inMenuBar: true)
        XCTAssertEqual(state.end(), .unchanged)
    }
}
