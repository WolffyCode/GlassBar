import XCTest
@testable import GlassBarCore

final class AXWindowMatchingTests: XCTestCase {
    private let distances: [CGFloat] = [4701,856,836,809,782,724,700,677,650,623,596,563,514,491,458,435,277,212,179,148]
    private let widths: [CGFloat] = [3845,20,27,27,58,24,23,27,27,27,33,49,23,33,23,158,65,33,31,148]
    private let ax: [(CGFloat, CGFloat)] = [(1086,24),(1112,24),(1195,26),(1219,25),(1244,24),(1272,24),(1298,24),(1323,35),(1356,51),(1405,25),(1428,35),(1461,25),(1488,153)]
    private let thirdPartyIndices = [2,3,5,6,7,8,9,10,11,12,13,14,15]

    private func observation(_ slot: Int, x: CGFloat, width: CGFloat, instance: String = "process-1") -> AXStatusItem {
        AXStatusItem(id: ItemKey(bundleID: "fixture", slot: slot), frame: CGRect(x:x,y:0,width:width,height:25), instanceID: "\(instance)-\(slot)")
    }
    private func observations() -> [AXStatusItem] {
        ax.enumerated().map { observation($0.offset,x:$0.element.0,width:$0.element.1) } +
        [observation(13,x:1063,width:22),observation(14,x:-2780,width:3842)]
    }
    private func rows(drawn: Bool = false) throws -> [MenuBarGeometry] {
        let displays = [MenuBarDisplay(id:1,frame:CGRect(x:0,y:0,width:1920,height:1080)), MenuBarDisplay(id:2,frame:CGRect(x:1920,y:-37,width:1728,height:1117))]
        var windows: [StatusWindow] = []
        for index in distances.indices {
            windows.append(StatusWindow(id:UInt32(index+1),frame:CGRect(x:1920-distances[index],y:drawn ? 0 : -74,width:widths[index],height:25),isDrawn:drawn))
            var distance = distances[index]
            var width = widths[index]
            if index == 4 { distance = 782; width = 24 }
            if index == 5 { distance = 758; width = 23 }
            if index == 6 { distance = 735; width = 58 }
            windows.append(StatusWindow(id:UInt32(index+101),frame:CGRect(x:3650-distance,y:-37,width:width,height:33),isDrawn:drawn))
        }
        return try displays.map { try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:windows,selectedDisplayID:$0.id)) }
    }
    func testRealSnapshotMatchesAllThirteenItemsAndBothControlsWithoutNames() throws {
        var matcher = ItemWindowMatcher()
        let result = matcher.resolve(observations:observations(),rows:try rows(),targetDisplayID:1)
        XCTAssertEqual(result.sourceDisplayID,1)
        XCTAssertEqual(result.rowMatchCounts[1],15)
        XCTAssertEqual(result.rowMatchCounts[2],0)
        for (slot,index) in thirdPartyIndices.enumerated() {
            XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:slot)]?.window?.id,UInt32(index+1))
        }
        XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:13)]?.window?.id,2)
        XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:14)]?.window?.id,1)
    }
    func testOtherRowUsesDistanceAndWidthAndRejectsOnlyReorderedEntries() throws {
        var matcher = ItemWindowMatcher()
        let result = matcher.resolve(observations:observations(),rows:try rows(),targetDisplayID:2)
        let items = (0..<13).compactMap { result.matches[ItemKey(bundleID:"fixture",slot:$0)]?.window }
        XCTAssertEqual(items.count,11)
        XCTAssertNil(result.matches[ItemKey(bundleID:"fixture",slot:2)]?.window)
        XCTAssertNil(result.matches[ItemKey(bundleID:"fixture",slot:3)]?.window)
        XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:13)]?.window?.id,102)
        XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:14)]?.window?.id,101)
    }
    func testRememberedWindowSurvivesInvalidPositionsAndFreshCentreEvidenceReplacesIt() throws {
        var matcher = ItemWindowMatcher()
        let visible = try rows(drawn: true)
        _ = matcher.resolve(observations:observations(),rows:visible,targetDisplayID:1)
        var stale = observations()
        stale[0] = observation(0,x:1.5,width:24)
        let remembered = matcher.resolve(observations:stale,rows:visible,targetDisplayID:1)
        XCTAssertEqual(remembered.matches[ItemKey(bundleID:"fixture",slot:0)]?.window?.id,3)
        stale[1] = observation(1,x:1085,width:24)
        let replaced = matcher.resolve(observations:stale,rows:visible,targetDisplayID:1)
        XCTAssertEqual(replaced.matches[ItemKey(bundleID:"fixture",slot:1)]?.window?.id,3)
        XCTAssertNil(replaced.matches[ItemKey(bundleID:"fixture",slot:0)]?.window)
    }
    func testWindowThatMovedDuringTheReadIsNotMatched() throws {
        var matcher = ItemWindowMatcher()
        let current = try rows()
        let before = current.flatMap(\.windows).map { window in
            window.id == 3 ? StatusWindow(id:3,frame:window.frame.offsetBy(dx:-30,dy:0),isDrawn:false) : window
        }
        let result = matcher.resolve(observations:observations(),rows:current,targetDisplayID:1,windowsBeforeRead:before)
        XCTAssertNil(result.matches[ItemKey(bundleID:"fixture",slot:0)]?.window)
        XCTAssertEqual(result.matches[ItemKey(bundleID:"fixture",slot:1)]?.window?.id,4)
    }
    func testExtraWindowOnTheOtherRowRejectsEveryProjection() throws {
        var matcher = ItemWindowMatcher()
        let displays = try rows().map(\.display)
        var windows = try rows().flatMap(\.windows)
        windows.append(StatusWindow(id:999,frame:CGRect(x:2000,y:-37,width:27,height:33),isDrawn:false))
        let uneven = try displays.map { try XCTUnwrap(MenuBarGeometry.resolve(displays:displays,primaryDisplayID:1,windows:windows,selectedDisplayID:$0.id)) }
        let result = matcher.resolve(observations:observations(),rows:uneven,targetDisplayID:2)
        XCTAssertTrue(result.matches.values.allSatisfy { $0.window == nil })
    }
}
