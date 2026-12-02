import XCTest
@testable import GlassBarCore

final class TargetDisplayTests: XCTestCase {
    let displays = [MenuBarDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)), MenuBarDisplay(id: 2, frame: CGRect(x: 1920, y: -37, width: 1728, height: 1117))]
    func rows(externalY: CGFloat = -62, drawn: Bool = false) -> [StatusWindow] {
        let widths: [CGFloat] = [27,27,58,24,23,27,27,27,21,27,23,21,23,158,65,33,31,148]
        let inner: [CGFloat] = [27,58,27,24,23,27,27,27,21,27,23,21,23,158,65,33,31,148]
        var result: [StatusWindow] = []
        var x: CGFloat = 1130
        for (index,width) in widths.enumerated() {
            result.append(StatusWindow(id: UInt32(index+1), frame: CGRect(x:x,y:externalY,width:width,height:25), isDrawn:drawn)); x += width
        }
        x = 2860
        for (index,width) in inner.enumerated() {
            result.append(StatusWindow(id:UInt32(index+101),frame:CGRect(x:x,y:-37,width:width,height:33),isDrawn:index>1)); x += width
        }
        return result
    }
    func testClickedDisplayWinsEvenWithTwoDrawnMenuBars() throws {
        let external = try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(externalY:0,drawn:true),selectedDisplayID:1))
        XCTAssertEqual(external.display.id,1)
        XCTAssertTrue(external.windows.allSatisfy { $0.frame.minY == 0 })
    }
    func testHiddenExternalRowBelongsToExternalDisplay() throws {
        let external = try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(),selectedDisplayID:1))
        XCTAssertEqual(external.windows.first?.frame.minY,-62)
        XCTAssertFalse(external.isMenuBarVisible)
    }
    func testEveryDisplayHasItsOwnMenuBarBand() throws {
        let external=try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(externalY:0,drawn:true),selectedDisplayID:1))
        let inner=try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(externalY:0,drawn:true),selectedDisplayID:2))
        XCTAssertEqual(external.menuBarBand,CGRect(x:0,y:0,width:1920,height:25))
        XCTAssertEqual(inner.menuBarBand,CGRect(x:1920,y:-37,width:1728,height:33))
    }
    func testTargetsAreReadyOnlyWhenTheBarShowsAndDrawsThem() throws {
        let hidden=try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(),selectedDisplayID:1))
        XCTAssertNil(hidden.drawnWindows([1]))
        let shown=try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(externalY:0,drawn:true),selectedDisplayID:1))
        XCTAssertEqual(shown.drawnWindows([3,1])?.map(\.id),[3,1])
        XCTAssertNil(shown.drawnWindows([1,999]))
        let inner=try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:rows(),selectedDisplayID:2))
        XCTAssertNil(inner.drawnWindows([101]))
        XCTAssertNotNil(inner.drawnWindows([103]))
    }
    func testLeftAndRightButtonsReachPressCommand() {
        let key=ItemKey(bundleID:"example",slot:0)
        for button in [ItemMouseButton.left,.right] {
            var state=InteractionCoordinator()
            _=state.send(.toggleClicked,at:0)
            XCTAssertEqual(state.send(.itemPressed(key,button),at:1),[.pressItem(key,button)])
        }
    }
}
