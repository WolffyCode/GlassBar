import XCTest
@testable import GlassBarCore

final class MenuWatchStateTests: XCTestCase {
    func testAMenuThatOpenedCountsAsClosedAfterThreeEmptyPolls() {
        var state = MenuWatchState()

        XCTAssertFalse(state.poll(menuWindowPresent: true, elapsed: 0.2))
        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 0.4))
        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 0.6))
        XCTAssertTrue(state.poll(menuWindowPresent: false, elapsed: 0.8))
    }

    func testAMenuThatComesBackResetsTheCount() {
        var state = MenuWatchState()
        _ = state.poll(menuWindowPresent: true, elapsed: 0.2)
        _ = state.poll(menuWindowPresent: false, elapsed: 0.4)
        _ = state.poll(menuWindowPresent: false, elapsed: 0.6)

        XCTAssertFalse(state.poll(menuWindowPresent: true, elapsed: 0.8))
        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 1.0))
        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 1.2))
        XCTAssertTrue(state.poll(menuWindowPresent: false, elapsed: 1.4))
    }

    func testWhenNoMenuEverAppearsItGivesUpAfterTwoSeconds() {
        var state = MenuWatchState()

        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 1.0))
        XCTAssertFalse(state.poll(menuWindowPresent: false, elapsed: 1.9))
        XCTAssertTrue(state.poll(menuWindowPresent: false, elapsed: 2.1))
    }

    func testWhetherAMenuWasSeenIsKnownAfterwards() {
        var seen = MenuWatchState()
        _ = seen.poll(menuWindowPresent: true, elapsed: 0.1)
        var notSeen = MenuWatchState()
        _ = notSeen.poll(menuWindowPresent: false, elapsed: 0.1)

        XCTAssertTrue(seen.sawMenu)
        XCTAssertFalse(notSeen.sawMenu)
    }
}
