import XCTest
@testable import GlassBarCore

final class ItemOrderTests: XCTestCase {
    private let magnet = ItemKey(bundleID: "magnet", slot: 0)
    private let iCopy = ItemKey(bundleID: "icopy", slot: 0)
    private let uu = ItemKey(bundleID: "uu", slot: 0)
    private let wps = ItemKey(bundleID: "wps", slot: 0)
    private let tailscale = ItemKey(bundleID: "tailscale", slot: 0)

    /// The separator collapsed off screen, the toggle at 1466; two items hidden, three shown.
    private var controls: ControlWindows {
        ControlWindows(toggle: StatusWindow(id: 2, frame: CGRect(x: 1466, y: 0, width: 25, height: 30), isDrawn: true),
                       separator: StatusWindow(id: 1, frame: CGRect(x: -2379, y: 0, width: 3845, height: 30), isDrawn: false))
    }

    private var frames: [ItemKey: CGRect] {
        [magnet: CGRect(x: -2433, y: 0, width: 27, height: 30), iCopy: CGRect(x: -2406, y: 0, width: 27, height: 30),
         uu: CGRect(x: 1491, y: 0, width: 24, height: 30), wps: CGRect(x: 1515, y: 0, width: 23, height: 30),
         tailscale: CGRect(x: 1538, y: 0, width: 27, height: 30)]
    }

    func testTheGroupsFollowTheMenuBarFromLeftToRight() {
        let order = ItemOrder.reading(frames, controls: controls)
        XCTAssertEqual(order.hidden, [magnet, iCopy])
        XCTAssertEqual(order.visible, [uu, wps, tailscale])
    }

    func testAnItemBetweenTheSeparatorAndTheToggleIsInNeitherGroup() {
        var frames = self.frames
        frames[wps] = CGRect(x: 1443, y: 0, width: 23, height: 30)
        XCTAssertFalse(ItemOrder.reading(frames, controls: controls).visible.contains(wps))
        XCTAssertFalse(ItemOrder.reading(frames, controls: controls).hidden.contains(wps))
    }

    func testMovesAcrossAndWithinGroupsLandWhereAsked() {
        let order = ItemOrder.reading(frames, controls: controls)
        XCTAssertEqual(order.applying(MovePlacement(collapsed: true, anchor: .before(iCopy)), to: wps).hidden, [magnet, wps, iCopy])
        XCTAssertEqual(order.applying(MovePlacement(collapsed: false, anchor: .end), to: uu).visible, [wps, tailscale, uu])
        XCTAssertEqual(order.applying(.standard(collapsed: false), to: iCopy).visible, [iCopy, uu, wps, tailscale])
        XCTAssertEqual(order.applying(.standard(collapsed: true), to: tailscale).hidden, [magnet, iCopy, tailscale])
        XCTAssertEqual(order.applying(MovePlacement(collapsed: false, anchor: .before(magnet)), to: uu).visible, [wps, tailscale, uu],
                       "an anchor in the other group counts as the end")
    }

    func testAnItemAlreadyInPlaceSatisfiesThePlacement() {
        let order = ItemOrder.reading(frames, controls: controls)
        XCTAssertTrue(order.satisfies(MovePlacement(collapsed: false, anchor: .before(wps)), for: uu))
        XCTAssertTrue(order.satisfies(.standard(collapsed: true), for: iCopy))
        XCTAssertTrue(order.satisfies(.standard(collapsed: false), for: uu))
        XCTAssertFalse(order.satisfies(MovePlacement(collapsed: false, anchor: .before(uu)), for: wps))
        XCTAssertFalse(order.satisfies(.standard(collapsed: true), for: uu))
    }

    func testTheDropPointIsTheLeftEdgeOfTheItemToGoBefore() {
        XCTAssertEqual(MoveLanding.x(for: MovePlacement(collapsed: false, anchor: .before(tailscale)), moving: uu, frames: frames, controls: controls), 1538)
        XCTAssertEqual(MoveLanding.x(for: MovePlacement(collapsed: true, anchor: .before(iCopy)), moving: wps, frames: frames, controls: controls), -2406)
        XCTAssertEqual(MoveLanding.x(for: MovePlacement(collapsed: true, anchor: .start), moving: wps, frames: frames, controls: controls), -2433)
    }

    func testTheGroupsEdgesKeepTheStandardMovesWhereTheyWere() {
        XCTAssertEqual(MoveLanding.x(for: .standard(collapsed: true), moving: uu, frames: frames, controls: controls), -2379, "the separator's left edge")
        XCTAssertEqual(MoveLanding.x(for: .standard(collapsed: false), moving: magnet, frames: frames, controls: controls), 1491, "the toggle's right edge")
        XCTAssertEqual(MoveLanding.x(for: MovePlacement(collapsed: false, anchor: .end), moving: magnet, frames: frames, controls: controls), 1565)
        XCTAssertNil(MoveLanding.x(for: .standard(collapsed: true), moving: ItemKey(bundleID: "gone", slot: 0), frames: frames, controls: controls))
    }
}
