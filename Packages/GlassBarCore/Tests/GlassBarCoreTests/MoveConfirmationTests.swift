import XCTest
@testable import GlassBarCore

final class MoveConfirmationTests: XCTestCase {
    private func window(_ id: UInt32, x: CGFloat, width: CGFloat) -> StatusWindow {
        StatusWindow(id: id, frame: CGRect(x: x, y: 0, width: width, height: 30), isDrawn: true)
    }

    private var controls: ControlWindows {
        ControlWindows(toggle: window(2, x: 1375, width: 25), separator: window(1, x: 1369, width: 6))
    }

    func testAnItemIsPlacedOnceTwoSamplesInARowShowItInPlace() {
        var watch = PlacementWatch()
        XCTAssertFalse(watch.sample(isPlaced: false))
        XCTAssertFalse(watch.sample(isPlaced: true))
        XCTAssertTrue(watch.sample(isPlaced: true), "still sliding is fine")
    }

    func testASampleOutOfPlaceStartsTheCountAgain() {
        var watch = PlacementWatch()
        XCTAssertFalse(watch.sample(isPlaced: true))
        XCTAssertFalse(watch.sample(isPlaced: false))
        XCTAssertFalse(watch.sample(isPlaced: true))
        XCTAssertTrue(watch.sample(isPlaced: true))
    }
}

final class ControlOrderTests: XCTestCase {
    private func window(_ id: UInt32, x: CGFloat, width: CGFloat) -> StatusWindow {
        StatusWindow(id: id, frame: CGRect(x: x, y: 0, width: width, height: 30), isDrawn: true)
    }

    func testWindowsCaughtMidMoveStillCountAsInOrder() {
        // From a field trace, read 6 ms after a move: the separator kept its old width, the toggle had moved.
        XCTAssertTrue(ControlWindows(toggle: window(2, x: 1495, width: 25), separator: window(1, x: -2345, width: 3845)).areInOrder)
        // Opened up, the two overlapped by a point of rounding.
        XCTAssertTrue(ControlWindows(toggle: window(2, x: 1436, width: 25), separator: window(1, x: 1431, width: 6)).areInOrder)
        XCTAssertTrue(ControlWindows(toggle: window(2, x: 1498, width: 25), separator: window(1, x: 1494, width: 6)).areInOrder)
    }

    func testAnOpenedSeparatorRightOfTheToggleIsOutOfOrder() {
        XCTAssertFalse(ControlWindows(toggle: window(2, x: 1436, width: 25), separator: window(1, x: 1461, width: 6)).areInOrder)
    }

    func testTheSeparatorBelongsLeftOfTheToggle() {
        XCTAssertTrue(ControlWindows(toggle: window(2, x: 1466, width: 25), separator: window(1, x: -2379, width: 3845)).areInOrder)
        XCTAssertFalse(ControlWindows(toggle: window(2, x: 1466, width: 25), separator: window(1, x: 1491, width: 6)).areInOrder)
    }
}

final class DragHoldTests: XCTestCase {
    func testWindowsHeldByADragSitBelowTheTopOfTheirRow() {
        XCTAssertTrue(DragHold.isHeld(CGRect(x: 1548, y: 3, width: 23, height: 30), rowMinY: 0, rowHeight: 30))
        XCTAssertTrue(DragHold.isHeld(CGRect(x: -3513, y: 30, width: 23, height: 30), rowMinY: 0, rowHeight: 30))
    }

    func testWindowsAtRestOrOnAnotherRowAreNotHeld() {
        XCTAssertFalse(DragHold.isHeld(CGRect(x: 1525, y: 0, width: 23, height: 30), rowMinY: 0, rowHeight: 30))
        XCTAssertFalse(DragHold.isHeld(CGRect(x: 3255, y: -37, width: 23, height: 30), rowMinY: 0, rowHeight: 30))
        XCTAssertFalse(DragHold.isHeld(CGRect(x: 3255, y: -37, width: 23, height: 30), rowMinY: -37, rowHeight: 30))
    }

    func testATallPanelOnTheStatusLevelIsNotAHeldItem() {
        // A weather app's hidden panel, 32 points below the laptop's 33-point row.
        XCTAssertFalse(DragHold.isHeld(CGRect(x: 991, y: -5, width: 332, height: 1200), rowMinY: -37, rowHeight: 33))
    }
}

final class StillnessWatchTests: XCTestCase {
    func testASlideWithLongPausesBetweenStepsIsNotAtRest() {
        // The toggle's x from a 3 ms field sampling near the end of a slide, sampled here every 10 ms.
        let steps: [(TimeInterval, CGFloat)] = [(2.273, 1399), (2.307, 1398), (2.341, 1397), (2.374, 1396), (2.424, 1395)]
        var watch = StillnessWatch()
        var time = 2.273
        while time < 2.43 {
            let x = steps.last { $0.0 <= time }!.1
            XCTAssertFalse(watch.sample([CGRect(x: x, y: 0, width: 25, height: 30)], at: time), "still sliding at \(time)")
            time += 0.01
        }
    }

    func testFramesUnchangedForLongerThanAnyStepAreAtRest() {
        var watch = StillnessWatch()
        let frame = [CGRect(x: 1395, y: 0, width: 25, height: 30)]
        XCTAssertFalse(watch.sample(frame, at: 0))
        XCTAssertFalse(watch.sample(frame, at: 0.07))
        XCTAssertTrue(watch.sample(frame, at: 0.12))
    }
}
