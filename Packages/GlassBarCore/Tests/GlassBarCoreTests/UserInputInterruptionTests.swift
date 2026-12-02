import XCTest
@testable import GlassBarCore

final class UserInputInterruptionTests: XCTestCase {
    func testInputWhileWaitingOnlyPostponesTheOperation() {
        var interruption = UserInputInterruption(startTime: 0, stage: .waiting)
        interruption.record(.press, event: "leftMouseDown", at: 1)
        interruption.record(.press, event: "flagsChanged", at: 1.5)
        interruption.record(.pointerMotion, event: "mouseMoved", at: 2)
        XCTAssertFalse(interruption.isInterrupted)
        XCTAssertFalse(interruption.didUserMovePointer)
        XCTAssertFalse(interruption.hasRested(for: 0.4, at: 2.3))
        XCTAssertTrue(interruption.hasRested(for: 0.4, at: 2.5))
    }

    func testAPressEndsABorrowedClickButMotionOnlyPostponesIt() {
        var interruption = UserInputInterruption(startTime: 0, stage: .borrowing)
        interruption.record(.pointerMotion, event: "mouseMoved", at: 1)
        XCTAssertFalse(interruption.isInterrupted)
        interruption.record(.press, event: "keyDown", at: 2)
        interruption.record(.press, event: "leftMouseDown", at: 3)
        XCTAssertEqual(interruption.abortingEvent, "keyDown")
    }

    func testAnyInputEndsAnOwnedDragAndMotionLeavesThePointerToTheUser() {
        var interruption = UserInputInterruption(startTime: 0, stage: .waiting)
        interruption.claimPointer()
        interruption.record(.pointerMotion, event: "mouseMoved", at: 1)
        XCTAssertEqual(interruption.abortingEvent, "mouseMoved")
        XCTAssertTrue(interruption.didUserMovePointer)
    }

    func testTheNextOperationOfASeriesStartsCleanButKeepsTheRestTime() {
        var interruption = UserInputInterruption(startTime: 0, stage: .waiting)
        interruption.claimPointer()
        interruption.record(.press, event: "leftMouseDown", at: 1)
        interruption.beginNextOperation()
        XCTAssertEqual(interruption.stage, .waiting)
        XCTAssertFalse(interruption.isInterrupted)
        XCTAssertFalse(interruption.didUserMovePointer)
        XCTAssertFalse(interruption.hasRested(for: 0.4, at: 1.3))
        XCTAssertTrue(interruption.hasRested(for: 0.4, at: 1.5))
    }
}
