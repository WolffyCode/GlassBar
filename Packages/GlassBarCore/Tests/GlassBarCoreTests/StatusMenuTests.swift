import XCTest
@testable import GlassBarCore

final class StatusMenuTests: XCTestCase {
    private func item(_ entry: PanelMenuEntry, file: StaticString = #filePath, line: UInt = #line) throws -> PanelMenuItem {
        guard case .item(let item) = entry else {
            XCTFail("expected an item", file: file, line: line)
            throw CancellationError()
        }
        return item
    }

    private let separator = MenuEntrySnapshot(title: "", isEnabled: false)

    func testSeparatorsAreTrimmedAndAlternatesLeftOutWhilePathsCountEveryRow() throws {
        let entries = PanelMenuEntry.entries(from: [
            separator,
            MenuEntrySnapshot(title: "打开", isEnabled: true),
            separator,
            separator,
            MenuEntrySnapshot(title: "打开（另一种）", isEnabled: true, isAlternate: true),
            MenuEntrySnapshot(title: "状态", isEnabled: false),
            separator,
        ])
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[1], .separator)
        XCTAssertEqual(try item(entries[0]).action, MenuAction(rowPath: [1], controlIndex: nil, rowTitle: "打开"))
        let status = try item(entries[2])
        XCTAssertFalse(status.isEnabled)
        XCTAssertEqual(status.action?.rowPath, [5])
    }

    func testAnUnreadableRowIsLeftOutWithoutMovingTheRowsAfterIt() throws {
        let entries = PanelMenuEntry.entries(from: [
            MenuEntrySnapshot(title: "连接", isEnabled: true),
            .unreadable,
            MenuEntrySnapshot(title: "退出", isEnabled: true),
        ])
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(try item(entries[1]).action, MenuAction(rowPath: [2], controlIndex: nil, rowTitle: "退出"))
    }

    func testAMenuOfOnlyUnreadableRowsShowsNothing() {
        XCTAssertEqual(ItemClickRoute(.menu([.unreadable, .unreadable]), button: .left), .emptyMenu)
    }

    func testSubmenusKeepMarksAndOnlyTheirRowsCanBePressed() throws {
        let entries = PanelMenuEntry.entries(from: [
            MenuEntrySnapshot(title: "模式", isEnabled: true, submenu: [
                MenuEntrySnapshot(title: "自动", isEnabled: true, markCharacter: "✓"),
                MenuEntrySnapshot(title: "部分", isEnabled: true, markCharacter: "-"),
                MenuEntrySnapshot(title: "手动", isEnabled: true),
            ]),
        ])
        let parent = try item(entries[0])
        XCTAssertNil(parent.action)
        let children = try XCTUnwrap(parent.submenu).map { try item($0) }
        XCTAssertEqual(children.map(\.mark), [.checked, .mixed, .unmarked])
        XCTAssertEqual(children[2].action?.rowPath, [0, 2])
    }

    func testShortcutsFollowTheAccessibilityModifierBits() throws {
        let entries = PanelMenuEntry.entries(from: [
            // Values read from real menus: Magnet's ⌃⌥← and a ⌃⇧C, then plain ⌘Q and an entry without a key.
            MenuEntrySnapshot(title: "左", isEnabled: true, commandCharacter: "←", commandModifiers: 14, commandVirtualKey: 123),
            MenuEntrySnapshot(title: "复制", isEnabled: true, commandCharacter: "C", commandModifiers: 13),
            MenuEntrySnapshot(title: "退出", isEnabled: true, commandCharacter: "Q", commandModifiers: 0),
            MenuEntrySnapshot(title: "关于", isEnabled: true, commandModifiers: 8),
        ])
        let shortcuts = try entries.map { try item($0).keyEquivalent }
        XCTAssertEqual(shortcuts[0], MenuKeyEquivalent(key: "\u{F702}", modifiers: [.option, .control]))
        XCTAssertEqual(shortcuts[1], MenuKeyEquivalent(key: "c", modifiers: [.shift, .control]))
        XCTAssertEqual(shortcuts[2], MenuKeyEquivalent(key: "q", modifiers: .command))
        XCTAssertNil(shortcuts[3])
    }

    func testACustomRowPressesItsControlAndShowsItsSwitch() throws {
        let toggle = MenuEntrySnapshot.CustomRow.Control(childIndex: 2, isOn: true)
        let entries = PanelMenuEntry.entries(from: [
            MenuEntrySnapshot(title: "连接", isEnabled: true, customRow: .init(text: "连接 已开启", control: toggle)),
            MenuEntrySnapshot(title: "", isEnabled: true, customRow: .init(text: "搜索", control: nil)),
        ])
        let connection = try item(entries[0])
        XCTAssertEqual(connection.action, MenuAction(rowPath: [0], controlIndex: 2, rowTitle: "连接"))
        XCTAssertEqual(connection.mark, .checked)
        XCTAssertTrue(connection.isEnabled)
        let text = try item(entries[1])
        XCTAssertEqual(text.title, "搜索")
        XCTAssertFalse(text.isEnabled)
    }

    func testTheClickRouteFollowsWhatTheMenuReadingFound() {
        XCTAssertEqual(ItemClickRoute(.noMenu, button: .left), .pressInPlace)
        XCTAssertEqual(ItemClickRoute(.noMenu, button: .right), .contextMenuByClick)
        XCTAssertEqual(ItemClickRoute(.menu([]), button: .left), .emptyMenu)
        XCTAssertEqual(ItemClickRoute(.menu([separator]), button: .left), .emptyMenu)
        XCTAssertEqual(ItemClickRoute(.failed("没有回应"), button: .left), .fail("没有回应"))
        let rows = [MenuEntrySnapshot(title: "打开", isEnabled: true)]
        XCTAssertEqual(ItemClickRoute(.menu(rows), button: .left), .panelMenu(PanelMenuEntry.entries(from: rows)))
        XCTAssertEqual(ItemClickRoute(.menu(rows), button: .right), .panelMenu(PanelMenuEntry.entries(from: rows)))
    }
}
