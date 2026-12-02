import XCTest
@testable import GlassBarCore

final class UnreadableMenuMemoryTests: XCTestCase {
    func testOneUnreadableReadIsNotEnough() {
        var memory = UnreadableMenuMemory()
        memory.record(isReadable: false, instance: "qq-1")
        XCTAssertFalse(memory.isConfirmedUnreadable("qq-1"))
    }

    func testTwoUnreadableReadsInARowConfirm() {
        var memory = UnreadableMenuMemory()
        memory.record(isReadable: false, instance: "qq-1")
        memory.record(isReadable: false, instance: "qq-1")
        XCTAssertTrue(memory.isConfirmedUnreadable("qq-1"))
    }

    func testAReadableReadInBetweenStartsOver() {
        var memory = UnreadableMenuMemory()
        memory.record(isReadable: false, instance: "app-1")
        memory.record(isReadable: true, instance: "app-1")
        memory.record(isReadable: false, instance: "app-1")
        XCTAssertFalse(memory.isConfirmedUnreadable("app-1"))
    }

    func testAnotherInstanceIsTriedAfresh() {
        var memory = UnreadableMenuMemory()
        memory.record(isReadable: false, instance: "qq-1")
        memory.record(isReadable: false, instance: "qq-1")
        XCTAssertFalse(memory.isConfirmedUnreadable("qq-2"))
    }

    func testAnItemWithoutInstanceIsNeverRemembered() {
        var memory = UnreadableMenuMemory()
        memory.record(isReadable: false, instance: "")
        memory.record(isReadable: false, instance: "")
        XCTAssertFalse(memory.isConfirmedUnreadable(""))
    }
}
