import AppKit
import ApplicationServices
import CoreGraphics
import GlassBarCore

// Moves a few status items back and forth across GlassBar's separator, unattended, with GlassBar's own
// CommandDragEvents (compiled in), and measures how reliable and how fast that is: per try whether the item
// followed the drag and landed on the asked-for side, how long until it was there, whether any other hidden
// item came into view on its row, and whether the pointer is back. It never moves GlassBar's toggle or
// separator, stops as soon as the separator is found right of the toggle, and in the end moves every item
// back to the side it started on, listing any it could not. GlassBar must be running with its items collapsed.
// Only run after explicit approval.
//
// Usage: move-soak-test [--items BUNDLE,BUNDLE] [--rounds N] [--max-seconds S] [--out FILE]

private let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
private let glassBarBundlePrefix = "com.wolffycode.glassbar"
private let toggleSlot = 0
private let separatorSlot = 1
private let defaultItems = ["com.crowdcafe.windowmagnet", "net.icheese.QuickRight", "cn.better365.iCopy", "com.netease.uuremote"]
/// Long enough to see the real spread of landing times, not just whether a short wait was enough.
private let landingTimeout: TimeInterval = 1.5
/// An item that has landed must still be there after this.
private let settleCheck: TimeInterval = 0.2
private let samplePoll: UInt64 = 5_000_000
private let pauseBetweenTries: UInt64 = 250_000_000
private let triesPerMove = 3
private let restoreTries = 5
private let dragReleaseTimeout: TimeInterval = 0.6
private let rowTolerance: CGFloat = 2
private let pointerTolerance: CGFloat = 1
private let messagingTimeout: Float = 1

struct ProbeError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    var items = defaultItems
    var rounds = 8
    var maxSeconds: TimeInterval = 300
    var output = "build/MoveSoakTest/soak-\(Int(Date().timeIntervalSince1970)).jsonl"
    /// Also tries moves while a full-screen app has slid the menu bar away, which GlassBar itself refuses, to
    /// find out whether that is safe: each try records whether the menu bar came down and whether the item is gone.
    var allowsSlidAwayBar = false

    static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var remaining = arguments[...]
        while let flag = remaining.popFirst() {
            if flag == "--slid-away-bar" {
                options.allowsSlidAwayBar = true
                continue
            }
            guard let value = remaining.popFirst() else { throw ProbeError(description: "\(flag) needs a value") }
            switch flag {
            case "--items": options.items = value.split(separator: ",").map(String.init)
            case "--rounds":
                guard let rounds = Int(value), rounds > 0 else { throw ProbeError(description: "--rounds needs a positive number") }
                options.rounds = rounds
            case "--max-seconds":
                guard let seconds = TimeInterval(value), seconds > 0 else { throw ProbeError(description: "--max-seconds needs a number") }
                options.maxSeconds = seconds
            case "--out": options.output = value
            default: throw ProbeError(description: "Usage: move-soak-test [--items BUNDLE,BUNDLE] [--rounds N] [--max-seconds S] [--out FILE] [--slid-away-bar]")
            }
        }
        return options
    }
}

// MARK: Reading

func statusWindows() -> [UInt32: StatusWindow] {
    let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    var result: [UInt32: StatusWindow] = [:]
    for record in records {
        guard (record[kCGWindowLayer as String] as? Int) == statusWindowLevel,
              let id = record[kCGWindowNumber as String] as? CGWindowID,
              let bounds = record[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
        result[id] = StatusWindow(id: id, frame: frame, isDrawn: record[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
    return result
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func axFrame(of element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero
    var extent = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return CGRect(origin: origin, size: extent)
}

func statusItems(ofBundle bundleID: String, prefix: Bool = false) -> (name: String, items: [AXUIElement])? {
    let app = NSWorkspace.shared.runningApplications.first { app in
        guard let id = app.bundleIdentifier else { return false }
        return prefix ? id.hasPrefix(bundleID) : id == bundleID
    }
    guard let app else { return nil }
    let application = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(application, messagingTimeout)
    guard let bar = attribute(application, kAXExtrasMenuBarAttribute),
          let items = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    return (app.localizedName ?? bundleID, items)
}

/// The window drawing an Accessibility item on the toggle's row: the one whose horizontal centre is nearest.
func window(of element: AXUIElement, onRowOf toggle: StatusWindow, in windows: [UInt32: StatusWindow]) -> StatusWindow? {
    guard let frame = axFrame(of: element) else { return nil }
    return windows.values
        .filter { abs($0.frame.minY - toggle.frame.minY) <= rowTolerance }
        .min { abs($0.frame.midX - frame.midX) < abs($1.frame.midX - frame.midX) }
}

func describe(_ rect: CGRect) -> String {
    "x=\(Int(rect.minX)) y=\(Int(rect.minY)) w=\(Int(rect.width))"
}

/// The display a window is on, by its centre; the main display when it is on none.
func display(of frame: CGRect) -> CGRect {
    var count: UInt32 = 0
    var display: CGDirectDisplayID = 0
    CGGetDisplaysWithPoint(CGPoint(x: frame.midX, y: frame.midY), 1, &display, &count)
    return CGDisplayBounds(count > 0 ? display : CGMainDisplayID())
}

func pointer() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

// MARK: Testing

struct Item {
    let bundleID: String
    let name: String
    let window: UInt32
    let startedHidden: Bool
}

struct Controls {
    let toggle: UInt32
    let separator: UInt32

    func live(_ windows: [UInt32: StatusWindow]) -> ControlWindows? {
        guard let toggle = windows[toggle], let separator = windows[separator] else { return nil }
        return ControlWindows(toggle: toggle, separator: separator)
    }
}

enum SoakError: Error, CustomStringConvertible {
    case controlsLost, controlsOutOfOrder, menuBarNotShown
    var description: String {
        switch self {
        case .controlsLost: return "GlassBar's toggle or separator window is gone"
        case .controlsOutOfOrder: return "the separator is right of the toggle; stopped before anything else moves"
        case .menuBarNotShown: return "the menu bar is not shown (pass --slid-away-bar to try while a full-screen app has slid it away)"
        }
    }
}

@MainActor
final class Soak {
    private let controls: Controls
    private let handle: FileHandle
    private let allowsSlidAwayBar: Bool
    private(set) var tries: [[String: Any]] = []
    /// The windows of the items under test, the only ones a drag can be holding.
    var itemWindows: Set<UInt32> = []

    init(controls: Controls, output: String, allowsSlidAwayBar: Bool) throws {
        self.controls = controls
        self.allowsSlidAwayBar = allowsSlidAwayBar
        let url = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: output, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: output) else { throw ProbeError(description: "Cannot write \(output)") }
        self.handle = handle
    }

    func emit(_ stage: String, _ fields: [String: Any]) {
        var record = fields
        record["stage"] = stage
        if stage == "try" { tries.append(record) }
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        handle.write(data)
        handle.write(Data("\n".utf8))
        print(String(decoding: data, as: UTF8.self))
        fflush(stdout)
    }

    func isHidden(_ item: Item) throws -> Bool {
        let windows = statusWindows()
        guard let live = controls.live(windows), let window = windows[item.window] else { throw SoakError.controlsLost }
        return live.hasPlaced(window.frame, collapsed: true)
    }

    /// Moves the item to the other side, or to `hidden` when given, with up to `limit` tries.
    func move(_ item: Item, hidden: Bool, phase: String, limit: Int) async throws -> Bool {
        for number in 1...limit {
            if try isHidden(item) == hidden { return true }
            if try await tryMove(item, hidden: hidden, phase: phase, try: number) { return true }
            try? await Task.sleep(nanoseconds: pauseBetweenTries)
        }
        return false
    }

    /// As the app does: a move starts only once no window on the row is held by an earlier drag.
    private func waitForDragsToEnd(rowOf toggle: StatusWindow) async {
        let deadline = Date().addingTimeInterval(dragReleaseTimeout)
        let watched = itemWindows.union([controls.toggle, controls.separator])
        while Date() < deadline, statusWindows().values.contains(where: {
            watched.contains($0.id) && DragHold.isHeld($0.frame, rowMinY: toggle.frame.minY, rowHeight: toggle.frame.height)
        }) {
            try? await Task.sleep(nanoseconds: samplePoll)
        }
    }

    private func tryMove(_ item: Item, hidden: Bool, phase: String, try number: Int) async throws -> Bool {
        if let toggle = statusWindows()[controls.toggle] { await waitForDragsToEnd(rowOf: toggle) }
        let before = statusWindows()
        guard let live = controls.live(before), let source = before[item.window] else { throw SoakError.controlsLost }
        guard live.areInOrder else { throw SoakError.controlsOutOfOrder }
        let screen = display(of: live.toggle.frame)
        let rowState = MenuBarRowState(row: live.toggle.frame, isDrawn: live.toggle.isDrawn, display: screen)
        guard rowState == .shown || (rowState == .slidAway && allowsSlidAwayBar) else { throw SoakError.menuBarNotShown }
        let rowHidden = Set(before.values.filter {
            !$0.isDrawn && $0.id != item.window && abs($0.frame.minY - live.toggle.frame.minY) <= rowTolerance
                && $0.frame.maxX <= live.separator.frame.minX + 1
        }.map(\.id))
        let route: DragRoute = hidden
            ? .place(item.window, from: source.frame, atX: live.separator.frame.minX, row: live.separator.frame, screen: screen)
            : .place(item.window, from: source.frame, atX: live.toggle.frame.maxX, row: live.toggle.frame, screen: screen)
        let pointerBefore = pointer()
        let startedAt = Date()
        let hasFollowed = await CommandDragEvents.perform(route)
        let sentMs = Int(Date().timeIntervalSince(startedAt) * 1000)

        var landedMs: Int?
        var exposed: Set<UInt32> = []
        var didMenuBarComeDown = false
        let deadline = Date().addingTimeInterval(landingTimeout)
        while Date() < deadline, landedMs == nil {
            let windows = statusWindows()
            exposed.formUnion(rowHidden.filter { windows[$0]?.isDrawn == true })
            if rowState == .slidAway, let toggle = windows[controls.toggle], toggle.frame.minY >= screen.minY - 1 {
                didMenuBarComeDown = true
            }
            if let live = controls.live(windows), let window = windows[item.window], live.hasPlaced(window.frame, collapsed: hidden) {
                landedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
            }
            try? await Task.sleep(nanoseconds: samplePoll)
        }
        try? await Task.sleep(nanoseconds: UInt64(settleCheck * 1_000_000_000))
        let after = statusWindows()
        // Landing counts only with the separator still left of the toggle.
        let stayed = landedMs != nil && (controls.live(after).map { live in
            live.areInOrder && (after[item.window].map { live.hasPlaced($0.frame, collapsed: hidden) } ?? false)
        } ?? false)
        let pointerAfter = pointer()
        emit("try", ["phase": phase, "item": item.name, "direction": hidden ? "hide" : "show", "try": number,
                     "followed": hasFollowed, "sentMs": sentMs, "landedMs": landedMs ?? -1, "stayed": stayed,
                     "otherHiddenItemsDrawn": exposed.count, "source": describe(source.frame),
                     "destination": "x=\(Int(route.destination.x)) y=\(Int(route.destination.y))",
                     "after": after[item.window].map { describe($0.frame) } ?? "gone",
                     "controlsInOrder": controls.live(after)?.areInOrder ?? false,
                     "menuBarSlidAway": rowState == .slidAway, "menuBarCameDown": didMenuBarComeDown,
                     "itemGone": after[item.window] == nil,
                     "pointerBack": abs(pointerAfter.x - pointerBefore.x) <= pointerTolerance && abs(pointerAfter.y - pointerBefore.y) <= pointerTolerance])
        return stayed
    }
}

// MARK: Summary

func percentile(_ values: [Int], _ fraction: Double) -> Int {
    guard !values.isEmpty else { return -1 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))]
}

func summary(_ tries: [[String: Any]], restoreFailures: [String], stopReason: String?, seconds: Int) -> String {
    var lines = ["# 移动浸泡测试", "", "用时 \(seconds) 秒，\(tries.count) 次尝试。" + (stopReason.map { "中途停止：\($0)。" } ?? ""), ""]
    lines.append("| 方向 | 尝试 | 到位并停住 | 首次即成的移动占比 | 到位耗时 中位/P90/最长 ms | 露出其他图标的尝试 | 指针未归位的尝试 |")
    lines.append("|---|---|---|---|---|---|---|")
    for direction in ["hide", "show"] {
        let ofDirection = tries.filter { $0["direction"] as? String == direction && $0["phase"] as? String == "soak" }
        let stayed = ofDirection.filter { $0["stayed"] as? Bool == true }
        let firstTries = ofDirection.filter { $0["try"] as? Int == 1 }
        let firstSuccesses = firstTries.filter { $0["stayed"] as? Bool == true }
        let landed = stayed.compactMap { $0["landedMs"] as? Int }
        let exposing = ofDirection.filter { ($0["otherHiddenItemsDrawn"] as? Int ?? 0) > 0 }.count
        let pointerMisses = ofDirection.filter { $0["pointerBack"] as? Bool == false }.count
        let firstRate = firstTries.isEmpty ? "-" : "\(firstSuccesses.count * 100 / firstTries.count)%"
        lines.append("| \(direction == "hide" ? "收起" : "还原") | \(ofDirection.count) | \(stayed.count) | \(firstRate) | \(percentile(landed, 0.5))/\(percentile(landed, 0.9))/\(landed.max() ?? -1) | \(exposing) | \(pointerMisses) |")
    }
    lines.append("")
    lines.append("| 图标 | 收起 成/试 | 还原 成/试 |")
    lines.append("|---|---|---|")
    let names = Array(NSOrderedSet(array: tries.compactMap { $0["item"] as? String })) as? [String] ?? []
    for name in names {
        let cells = ["hide", "show"].map { direction -> String in
            let ofItem = tries.filter { $0["item"] as? String == name && $0["direction"] as? String == direction && $0["phase"] as? String == "soak" }
            return "\(ofItem.filter { $0["stayed"] as? Bool == true }.count)/\(ofItem.count)"
        }
        lines.append("| \(name) | \(cells[0]) | \(cells[1]) |")
    }
    lines.append("")
    let slidAwayTries = tries.filter { $0["menuBarSlidAway"] as? Bool == true }
    if !slidAwayTries.isEmpty {
        let cameDown = slidAwayTries.filter { $0["menuBarCameDown"] as? Bool == true }.count
        let gone = slidAwayTries.filter { $0["itemGone"] as? Bool == true }.count
        let stayed = slidAwayTries.filter { $0["stayed"] as? Bool == true }.count
        lines.append("菜单栏被收起时的尝试 \(slidAwayTries.count) 次：到位 \(stayed)，菜单栏被拉下 \(cameDown)，图标消失 \(gone)。")
        lines.append("")
    }
    lines.append(restoreFailures.isEmpty ? "结束时所有图标都回到了开始时的一侧。" : "没能回到开始时一侧的图标：\(restoreFailures.joined(separator: "、"))。请在 GlassBar 设置里手动调整。")
    return lines.joined(separator: "\n")
}

// MARK: Running

@MainActor
func run(_ options: Options) async throws {
    let startedAt = Date()
    guard AXIsProcessTrusted() else { throw ProbeError(description: "The terminal running this needs Accessibility permission") }
    var windows = statusWindows()
    guard let glassBar = statusItems(ofBundle: glassBarBundlePrefix, prefix: true), glassBar.items.count > separatorSlot,
          let toggleFrame = axFrame(of: glassBar.items[toggleSlot]), let separatorFrame = axFrame(of: glassBar.items[separatorSlot]),
          // Every display has a row of status windows; only the drawn one is the menu bar in use.
          let toggle = windows.values.filter({ $0.isDrawn || options.allowsSlidAwayBar }).min(by: { abs($0.frame.midX - toggleFrame.midX) < abs($1.frame.midX - toggleFrame.midX) }),
          let separator = windows.values.filter({ abs($0.frame.minY - toggle.frame.minY) <= rowTolerance })
              .min(by: { abs($0.frame.midX - separatorFrame.midX) < abs($1.frame.midX - separatorFrame.midX) }) else {
        throw ProbeError(description: "GlassBar is not running, or its toggle and separator cannot be found")
    }
    let controls = Controls(toggle: toggle.id, separator: separator.id)
    guard controls.live(windows)?.areInOrder == true else { throw SoakError.controlsOutOfOrder }
    let soak = try Soak(controls: controls, output: options.output, allowsSlidAwayBar: options.allowsSlidAwayBar)

    var items: [Item] = []
    for bundleID in options.items {
        guard let found = statusItems(ofBundle: bundleID), let element = found.items.first,
              let window = window(of: element, onRowOf: toggle, in: windows), let live = controls.live(windows) else {
            soak.emit("skipped", ["item": bundleID, "reason": "not running or no status item on GlassBar's row"])
            continue
        }
        let item = Item(bundleID: bundleID, name: found.name, window: window.id, startedHidden: live.hasPlaced(window.frame, collapsed: true))
        items.append(item)
        soak.emit("item", ["item": item.name, "bundleID": bundleID, "window": Int(item.window), "frame": describe(window.frame), "startedHidden": item.startedHidden])
    }
    soak.itemWindows = Set(items.map(\.window))
    windows = statusWindows()
    soak.emit("controls", ["toggle": describe(toggle.frame), "separator": describe(windows[separator.id]?.frame ?? .zero)])

    var stopReason: String?
    rounds: for round in 1...options.rounds {
        for item in items {
            guard Date().timeIntervalSince(startedAt) < options.maxSeconds else {
                stopReason = "reached --max-seconds"
                break rounds
            }
            do {
                let hide = try !soak.isHidden(item)
                if try await !soak.move(item, hidden: hide, phase: "soak", limit: triesPerMove) {
                    soak.emit("failed", ["item": item.name, "round": round, "direction": hide ? "hide" : "show"])
                }
            } catch {
                stopReason = String(describing: error)
                break rounds
            }
        }
    }

    var restoreFailures: [String] = []
    for item in items {
        let isBack = (try? await soak.move(item, hidden: item.startedHidden, phase: "restore", limit: restoreTries)) ?? false
        if !isBack { restoreFailures.append(item.name) }
    }
    let seconds = Int(Date().timeIntervalSince(startedAt))
    soak.emit("done", ["seconds": seconds, "stopReason": stopReason ?? "", "restoreFailures": restoreFailures])
    let page = summary(soak.tries, restoreFailures: restoreFailures, stopReason: stopReason, seconds: seconds)
    let summaryPath = (options.output as NSString).deletingPathExtension + ".md"
    try page.write(toFile: summaryPath, atomically: true, encoding: .utf8)
    print(page)
    print("records: \(options.output)\nsummary: \(summaryPath)")
}

Task { @MainActor in
    do {
        try await run(try Options.parse(Array(CommandLine.arguments.dropFirst())))
        exit(0)
    } catch {
        CursorConcealment.show()
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}
RunLoop.main.run()
