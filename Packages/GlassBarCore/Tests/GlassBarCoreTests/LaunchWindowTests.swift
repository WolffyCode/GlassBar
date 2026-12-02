import XCTest
@testable import GlassBarCore

final class LaunchWindowTests: XCTestCase {
    func testUserLaunchOpensSettings() {
        XCTAssertEqual(LaunchWindow.atLaunch(.byUser, needsPermission: false), .settings)
    }

    func testLoginItemLaunchStaysQuiet() {
        XCTAssertEqual(LaunchWindow.atLaunch(.asLoginItem, needsPermission: false), .none)
    }

    func testRelaunchAfterUpdateStaysQuiet() {
        XCTAssertEqual(LaunchWindow.atLaunch(.afterUpdate, needsPermission: false), .none)
    }

    func testMissingPermissionShowsOnboardingHoweverStarted() {
        for start in [LaunchWindow.Start.byUser, .asLoginItem, .afterUpdate] {
            XCTAssertEqual(LaunchWindow.atLaunch(start, needsPermission: true), .onboarding)
        }
    }

    func testAFreshRelaunchMarkBelongsToThisLaunch() {
        let now = Date()
        XCTAssertTrue(LaunchWindow.isUpdateRelaunch(markedAt: now.addingTimeInterval(-5), now: now))
    }

    func testAnOldOrMissingMarkDoesNot() {
        let now = Date()
        XCTAssertFalse(LaunchWindow.isUpdateRelaunch(markedAt: nil, now: now))
        XCTAssertFalse(LaunchWindow.isUpdateRelaunch(markedAt: now.addingTimeInterval(-LaunchWindow.updateRelaunchWindow - 1), now: now))
        XCTAssertFalse(LaunchWindow.isUpdateRelaunch(markedAt: now.addingTimeInterval(60), now: now))
    }
}
