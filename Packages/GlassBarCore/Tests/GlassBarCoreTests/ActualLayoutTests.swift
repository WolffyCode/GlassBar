import XCTest
@testable import GlassBarCore

final class ActualLayoutTests: XCTestCase {
    func testVisibleDefaultsNeverPopulatePanelAndGapNeedsRealCollection() {
        let toggle = CGRect(x:1110,y:0,width:20,height:25)
        let separator = CGRect(x:-2735,y:0,width:3845,height:25)
        func item(_ name:String,_ x:CGFloat,_ drawn:ItemPositionState)->BarItem {
            BarItem(id:ItemKey(bundleID:name,slot:0),bundleID:name,appName:name,title:"",frame:CGRect(x:x,y:0,width:20,height:25),positionState:drawn,windowID:1)
        }
        let visible=item("visible",1130,.onScreen)
        let hidden=item("hidden",-2800,.offScreen)
        let gap=item("gap",1080,.onScreen)
        let layout=MenuBarLayout.resolve(Inventory(items:[visible,hidden,gap]),toggle:toggle,separator:separator)
        XCTAssertEqual(layout.hidden,[hidden])
        XCTAssertEqual(layout.requiresCollection,[gap.id])
        XCTAssertFalse(layout.hidden.contains(visible))
    }
    func testNoBoundaryCannotClaimItemsAreHidden() {
        let item=BarItem(id:ItemKey(bundleID:"a",slot:0),bundleID:"a",appName:"a",title:"",frame:nil,positionState:.offScreen)
        let layout = MenuBarLayout.resolve(Inventory(items:[item]),toggle:nil,separator:nil)
        XCTAssertTrue(layout.hidden.isEmpty)
        XCTAssertTrue(layout.visible.isEmpty)
        XCTAssertEqual(layout.unresolved,[item])
    }
    func testAMoveIsConfirmedFromTheWindowsEvenWhenTheyMerelyTouch() {
        // Seen after moving an item that was then reported as unconfirmed: it ends where the separator begins.
        func window(_ id: UInt32, _ x: CGFloat, _ width: CGFloat) -> StatusWindow {
            StatusWindow(id: id, frame: CGRect(x: x, y: 0, width: width, height: 33), isDrawn: false)
        }
        let controls = ControlWindows(toggle: window(1, 1092, 25), separator: window(2, 1086, 6))
        let collapsedItem = CGRect(x: 1059, y: 0, width: 27, height: 33)
        XCTAssertTrue(controls.hasPlaced(collapsedItem, collapsed: true))
        XCTAssertFalse(controls.hasPlaced(collapsedItem, collapsed: false))
        XCTAssertTrue(controls.hasPlaced(CGRect(x: 1117, y: 0, width: 27, height: 33), collapsed: false))
        XCTAssertFalse(controls.hasPlaced(CGRect(x: 1241, y: 0, width: 27, height: 33), collapsed: true))
    }
    func testOperationLeaseRejectsConcurrentAndStaleRelease() throws {
        var gate=InputOperationGate()
        let first=try XCTUnwrap(gate.acquire())
        XCTAssertNil(gate.acquire())
        gate.release(first+1)
        XCTAssertNil(gate.acquire())
        gate.release(first)
        XCTAssertNotNil(gate.acquire())
    }
}

final class MenuBarPresenceTests: XCTestCase {
    /// The main display's 30-point bar, and the laptop's 33-point bar above it, from field traces.
    private let rows = [CGRect(x: 0, y: 0, width: 1920, height: 30), CGRect(x: 1920, y: -37, width: 1730, height: 33)]

    func testHiddenAndShownItemsAreOnAMenuBar() {
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: -2541, y: 3, width: 27, height: 24), rows: rows), "hidden, off screen")
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: 1498, y: 3, width: 27, height: 24), rows: rows))
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: 3223, y: -34, width: 27, height: 26), rows: rows), "the laptop's bar")
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: 1380.5, y: 2.5, width: 24, height: 25), rows: rows))
    }

    func testItemsOnAMenuBarSlidAwayByAFullScreenAppAreStillOnIt() {
        // From a field trace: the main display's row of status windows at y=-62, items reported at y=-59.
        let display = MenuBarDisplay(id: 3, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let laptop = MenuBarDisplay(id: 1, frame: CGRect(x: 1920, y: -37, width: 1730, height: 1117))
        let slidAway = [StatusWindow(id: 66, frame: CGRect(x: 1480, y: -62, width: 27, height: 30), isDrawn: false),
                        StatusWindow(id: 9, frame: CGRect(x: 1890, y: -62, width: 30, height: 30), isDrawn: false)]
        let laptopRow = [StatusWindow(id: 10, frame: CGRect(x: 3620, y: -37, width: 30, height: 33), isDrawn: true)]
        let rows = [display, laptop].compactMap {
            MenuBarGeometry.resolve(displays: [display, laptop], primaryDisplayID: 3, windows: slidAway + laptopRow, selectedDisplayID: $0.id)
        }.map(\.rowBand)
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: 1480.5, y: -59, width: 24, height: 24), rows: rows))
        XCTAssertTrue(MenuBarPresence.isOnMenuBar(CGRect(x: 1339, y: -59, width: 26, height: 24), rows: rows))
        XCTAssertFalse(MenuBarPresence.isOnMenuBar(CGRect(x: -25.5, y: -1, width: 24, height: 24), rows: rows), "still off every row")
    }

    func testAnItemDraggedOutOfTheBarIsOnNone() {
        // 闪电右键 after a drag let go outside the bar: Accessibility put it at (-25.5, -1).
        XCTAssertFalse(MenuBarPresence.isOnMenuBar(CGRect(x: -25.5, y: -1, width: 51, height: 24), rows: rows))
        XCTAssertFalse(MenuBarPresence.isOnMenuBar(nil, rows: rows))
    }
}

final class MenuBarRowStateTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let laptop = CGRect(x: 1920, y: -37, width: 1730, height: 1117)

    func testARowAtTheDisplaysTopThatIsDrawnIsShown() {
        XCTAssertEqual(MenuBarRowState(row: CGRect(x: 1466, y: 0, width: 25, height: 30), isDrawn: true, display: main), .shown)
        XCTAssertEqual(MenuBarRowState(row: CGRect(x: 3101, y: -37, width: 25, height: 33), isDrawn: true, display: laptop), .shown)
    }

    func testARowAboveTheDisplayWasSlidAwayByAFullScreenApp() {
        // From a field trace: the main display's row at y = -62 while a full-screen app was in front.
        XCTAssertEqual(MenuBarRowState(row: CGRect(x: 1466, y: -62, width: 25, height: 30), isDrawn: false, display: main), .slidAway)
    }

    func testARowInPlaceThatIsNotDrawnBelongsToAMenuBarNotInUse() {
        XCTAssertEqual(MenuBarRowState(row: CGRect(x: 1466, y: 0, width: 25, height: 30), isDrawn: false, display: main), .notDrawn)
    }
}
