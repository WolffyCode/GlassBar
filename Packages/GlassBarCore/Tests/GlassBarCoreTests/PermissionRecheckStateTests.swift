import XCTest
@testable import GlassBarCore

final class PermissionRecheckStateTests: XCTestCase {
    func testNotificationStartsFiniteChecksThenReturnsToIdle() {
        var state = PermissionRecheckState()
        XCTAssertNil(state.nextDelay())
        state.notificationReceived()
        var delays: [Double] = []
        while let delay = state.nextDelay() { delays.append(delay) }
        XCTAssertEqual(delays, [0.1, 0.3, 1, 2])
        XCTAssertNil(state.nextDelay())
    }

    func testAnotherNotificationRestartsBoundedWindow() {
        var state = PermissionRecheckState()
        state.notificationReceived()
        _ = state.nextDelay()
        _ = state.nextDelay()
        state.notificationReceived()
        XCTAssertEqual(state.nextDelay(), 0.1)
        state.cancel()
        XCTAssertNil(state.nextDelay())
    }
}
