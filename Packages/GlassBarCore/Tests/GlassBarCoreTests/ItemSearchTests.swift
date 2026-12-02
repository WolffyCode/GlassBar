import XCTest
@testable import GlassBarCore

final class ItemSearchTests: XCTestCase {
    func testAnEmptySearchKeepsEverythingAndMarksNothing() {
        let search = ItemSearch("   ")
        XCTAssertFalse(search.isActive)
        XCTAssertTrue(search.matches("微信"))
        XCTAssertNil(search.matchedRange(in: "微信"))
    }

    func testTheNameHasToContainWhatWasTyped() {
        XCTAssertTrue(ItemSearch("网易").matches("网易云音乐"))
        XCTAssertFalse(ItemSearch("音乐会").matches("网易云音乐"))
    }

    func testCaseAccentsWidthAndOuterSpacesDoNotMatter() {
        XCTAssertTrue(ItemSearch(" wps ").matches("WPS Office"))
        XCTAssertTrue(ItemSearch("cafe").matches("Café"))
        XCTAssertTrue(ItemSearch("ｑｑ").matches("QQ"))
    }

    func testTheMatchedPartIsTheOneInTheName() throws {
        let name = "WPS Office"
        let range = try XCTUnwrap(ItemSearch("off").matchedRange(in: name))
        XCTAssertEqual(String(name[range]), "Off")
    }
}
