import XCTest
@testable import GlassBarCore

final class OpenedWindowKindTests: XCTestCase {
    private let standard = "AXStandardWindow"

    func testAppsThatAnswerWithTheirMainWindowAreLeftThere() {
        // QQ: a standard window. WeChat: an ordinary window Accessibility does not describe.
        XCTAssertEqual(OpenedWindowKind(level: 0, subrole: standard, standardSubrole: standard), .main)
        XCTAssertEqual(OpenedWindowKind(level: 0, subrole: nil, standardSubrole: standard), .main)
    }

    func testPopupsAndMenusAreToldApart() {
        // WPS: a dialog at the status level's neighbour, 24.
        XCTAssertEqual(OpenedWindowKind(level: 24, subrole: "AXDialog", standardSubrole: standard), .popup)
        XCTAssertEqual(OpenedWindowKind(level: 3, subrole: "AXDialog", standardSubrole: standard), .popup)
        // QQ's right-click menu, at level 101.
        XCTAssertEqual(OpenedWindowKind(level: 101, subrole: nil, standardSubrole: standard), .menu)
    }
}
