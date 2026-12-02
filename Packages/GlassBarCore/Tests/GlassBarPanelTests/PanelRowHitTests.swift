import AppKit
import XCTest
import GlassBarCore
@testable import GlassBarPanel

/// Clicks real panel views at every icon and checks which item each one reports, while icons come and go and
/// change places. The expected positions are worked out from the style, not read back from the views.
@MainActor
final class PanelRowHitTests: XCTestCase {
    private let style = PanelStyle()
    /// Close enough to an icon's edge to catch an off-by-one in its placement.
    private let edgeInset: CGFloat = 1

    private func item(_ name: String) -> BarItem {
        BarItem(id: ItemKey(bundleID: "test.\(name)", slot: 0), bundleID: "test.\(name)", appName: name,
                title: "", frame: nil, positionState: .offScreen)
    }

    private func show(_ names: [String], on row: PanelRowView, failure: String? = nil) {
        let content = PanelContent(items: names.map(item), emptyMessage: nil, failureMessage: failure)
        _ = row.show(content, image: { _ in nil })
    }

    private func click(_ row: PanelRowView, at point: CGPoint, button: ItemMouseButton = .left) -> (ItemKey, ItemMouseButton)? {
        var reported: (ItemKey, ItemMouseButton)?
        row.onItemPressed = { key, pressed in reported = (key, pressed) }
        guard let target = row.hitTest(point) else { return nil }
        let type: NSEvent.EventType = button == .left ? .leftMouseDown : .rightMouseDown
        let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        if button == .left { target.mouseDown(with: event) } else { target.rightMouseDown(with: event) }
        return reported
    }

    /// The icon's rectangle in the row: icons sit in a line between the paddings.
    private func expectedIconFrame(index: Int) -> CGRect {
        let x = style.padding + CGFloat(index) * (style.iconSize + style.iconGap)
        return CGRect(x: x, y: style.padding, width: style.iconSize, height: style.iconSize)
    }

    private func assertEveryIconReportsItself(_ names: [String], on row: PanelRowView,
                                              file: StaticString = #filePath, line: UInt = #line) {
        for (index, name) in names.enumerated() {
            let icon = expectedIconFrame(index: index)
            let points = [CGPoint(x: icon.midX, y: icon.midY),
                          CGPoint(x: icon.minX + edgeInset, y: icon.midY),
                          CGPoint(x: icon.maxX - edgeInset, y: icon.midY)]
            for point in points {
                XCTAssertEqual(click(row, at: point)?.0, item(name).id, "\(name) at \(point) in \(names)", file: file, line: line)
            }
            if index + 1 < names.count {
                let gap = CGPoint(x: icon.maxX + style.iconGap / 2, y: icon.midY)
                XCTAssertNil(click(row, at: gap)?.0, "gap after \(name) in \(names)", file: file, line: line)
            }
        }
    }

    func testEveryIconReportsItsOwnItemAcrossAdditionsRemovalsAndReordering() {
        let row = PanelRowView(style: style)
        let sequences = [
            ["WPS", "Magnet", "UU远程"],
            ["WPS", "UU远程"],
            ["UU远程", "WPS", "Magnet"],
            ["微信", "UU远程", "WPS", "Magnet", "QQ"],
            ["QQ"],
            ["Magnet", "QQ", "微信", "WPS"],
        ]
        for names in sequences {
            show(names, on: row)
            // No layout pass runs between showing and clicking: a click must never meet stale positions.
            assertEveryIconReportsItself(names, on: row)
        }
    }

    func testAFailureMessageNeitherMovesNorWidensTheIcons() {
        let row = PanelRowView(style: style)
        let names = ["Magnet", "WPS"]
        show(names, on: row)
        let size = row.frame.size
        show(names, on: row, failure: "已按下图标，但应用没有打开任何窗口。")
        XCTAssertEqual(row.frame.size, size)
        XCTAssertEqual(row.content?.notice, "已按下图标，但应用没有打开任何窗口。")
        assertEveryIconReportsItself(names, on: row)
    }

    func testGuidanceTakesTheIconsPlaceInAnEmptyPanel() {
        let row = PanelRowView(style: style)
        let content = PanelContent(items: [], emptyMessage: "还没有收起的图标。按住 ⌘ 拖动图标。", failureMessage: nil)
        let size = row.show(content, image: { _ in nil })
        XCTAssertNil(content.notice, "there are no icons to show it apart from")
        XCTAssertGreaterThan(size.height, style.size(forContentSize: .zero).height)
        XCTAssertLessThanOrEqual(size.width, style.size(forContentSize: CGSize(width: style.guidanceWidthLimit, height: 0)).width)
    }

    func testTheOpenIconStaysMarkedThroughContentChanges() {
        let row = PanelRowView(style: style)
        row.activeItem = item("WPS").id
        show(["WPS", "Magnet"], on: row)
        XCTAssertEqual((row.slot(for: item("WPS").id) as? SlotView)?.isActive, true)
        XCTAssertEqual((row.slot(for: item("Magnet").id) as? SlotView)?.isActive, false)
        show(["Magnet"], on: row)
        show(["WPS", "Magnet"], on: row)
        XCTAssertEqual((row.slot(for: item("WPS").id) as? SlotView)?.isActive, true)
        row.activeItem = nil
        XCTAssertEqual((row.slot(for: item("WPS").id) as? SlotView)?.isActive, false)
    }

    func testPanelSummariesLeaveErrorCodesToTheLog() {
        let failure = ItemPressFailure.menuUnavailable("菜单项读取中断（辅助功能错误 -25202）。")
        XCTAssertFalse(failure.panelSummary.contains("25202"))
        XCTAssertNotEqual(failure.panelSummary, failure.message)
    }

    func testARightClickReportsTheRightButton() {
        let row = PanelRowView(style: style)
        show(["WPS", "Magnet"], on: row)
        let icon = expectedIconFrame(index: 1)
        let reported = click(row, at: CGPoint(x: icon.midX, y: icon.midY), button: .right)
        XCTAssertEqual(reported?.0, item("Magnet").id)
        XCTAssertEqual(reported?.1, .right)
    }

    func testAKeptIconFollowsItsItemWhenNeighboursChange() {
        let row = PanelRowView(style: style)
        show(["WPS", "Magnet"], on: row)
        let wpsView = row.slot(for: item("WPS").id)
        show(["Magnet", "WPS"], on: row)
        XCTAssertTrue(row.slot(for: item("WPS").id) === wpsView, "kept, so it does not blink")
        XCTAssertEqual(wpsView?.frame.minX, expectedIconFrame(index: 1).minX)
    }
}
