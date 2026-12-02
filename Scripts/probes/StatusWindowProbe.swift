import AppKit
import ApplicationServices
import CoreGraphics

// This executable is deliberately separate from GlassBar and is only run after explicit approval.
@MainActor
final class StatusWindowProbe: NSObject, NSApplicationDelegate {
    private static let itemLength: CGFloat = 24
    private static let sampleDelays: [TimeInterval] = [1, 3]
    private static let removalDelay: TimeInterval = 4
    private static let cleanupDelay: TimeInterval = 0.5
    private let marker = "GlassBarWindowProbe-\(ProcessInfo.processInfo.processIdentifier)"
    private var item: NSStatusItem?
    private var originalWindowIDs: Set<CGWindowID> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        originalWindowIDs = Set(statusRecords().compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        emit([
            "stage": "environment",
            "pid": ProcessInfo.processInfo.processIdentifier,
            "bundleID": Bundle.main.bundleIdentifier ?? "",
            "executable": Bundle.main.executablePath ?? "",
            "marker": marker,
            "screenRecordingPreflight": CGPreflightScreenCaptureAccess(),
            "accessibilityTrusted": AXIsProcessTrusted(),
            "primaryDisplayID": CGMainDisplayID(),
            "displays": displayRecords(),
            "permissionScope": "These permissions describe this probe's execution context, not the running GlassBar process.",
        ])
        snapshot(stage: "before-creation")
        let statusItem = NSStatusBar.system.statusItem(withLength: Self.itemLength)
        statusItem.button?.title = "GP"
        statusItem.button?.toolTip = marker
        statusItem.button?.window?.title = marker
        item = statusItem
        for delay in Self.sampleDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                snapshot(stage: "sample-\(Int(delay))s")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.removalDelay) { [self] in
            removeItem()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.cleanupDelay) { [self] in
                snapshot(stage: "after-removal")
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeItem()
    }

    private func removeItem() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
    }

    private func snapshot(stage: String) {
        let allRecords = windowRecords()
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let statuses = allRecords.filter { ($0[kCGWindowLayer as String] as? Int) == statusLevel }
        let localWindow = item?.button?.window
        let localID = localWindow.flatMap { $0.windowNumber > 0 ? CGWindowID($0.windowNumber) : nil }
        let names = Set([marker, localWindow?.title ?? "", Bundle.main.bundleIdentifier ?? "", ProcessInfo.processInfo.processName, "GP"].filter { !$0.isEmpty })
        let corresponding = allRecords.filter { record in
            guard let localID else { return false }
            return (record[kCGWindowNumber as String] as? CGWindowID) == localID
        }
        let sameName = statuses.filter {
            guard let name = $0[kCGWindowName as String] as? String else { return false }
            return names.contains(name)
        }
        let added = statuses.filter {
            guard let id = $0[kCGWindowNumber as String] as? CGWindowID else { return false }
            return !originalWindowIDs.contains(id)
        }
        let foreign = statuses.filter { ($0[kCGWindowOwnerPID as String] as? Int) != Int(ProcessInfo.processInfo.processIdentifier) }
        let nonemptyNames = foreign.filter { ($0[kCGWindowName as String] as? String)?.isEmpty == false }.count
        let missingNames = foreign.filter { $0[kCGWindowName as String] == nil }.count
        var local: [String: Any] = ["exists": localWindow != nil]
        if let localWindow {
            let frame = localWindow.frame
            let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
            local["windowNumber"] = localWindow.windowNumber
            local["title"] = localWindow.title
            local["appKitFrame"] = frameRecord(frame)
            local["convertedCGFrame"] = frameRecord(CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height))
            local["requestedItemLength"] = Self.itemLength
        }
        emit([
            "stage": stage,
            "screenRecordingPreflight": CGPreflightScreenCaptureAccess(),
            "inProcessWindow": local,
            "exactIDRecords": corresponding.map(describe),
            "queriedNames": names.sorted(),
            "sameNameRecords": sameName.map(describe),
            "newStatusRecordsSinceBaseline": added.map(describe),
            "allStatusRecords": statuses.map(describe),
            "foreignNameVisibility": ["total": foreign.count, "nonempty": nonemptyNames, "missing": missingNames, "emptyOrNonString": foreign.count - nonemptyNames - missingNames],
            "interpretation": "A missing name is distinct from a missing window. New records and equal names alone do not prove identity. No permissions are requested.",
        ])
    }

    private func windowRecords() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    private func statusRecords() -> [[String: Any]] {
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        return windowRecords().filter { ($0[kCGWindowLayer as String] as? Int) == statusLevel }
    }

    private func describe(_ record: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        let fields = [("windowID", kCGWindowNumber), ("ownerPID", kCGWindowOwnerPID),
                      ("ownerName", kCGWindowOwnerName), ("name", kCGWindowName),
                      ("layer", kCGWindowLayer), ("isDrawn", kCGWindowIsOnscreen)]
        for (label, key) in fields {
            result[label] = record[key as String] ?? NSNull()
        }
        if let bounds = record[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) {
            result["cgFrame"] = frameRecord(frame)
        }
        let name = record[kCGWindowName as String] as? String
        if record[kCGWindowName as String] == nil {
            result["nameDisclosure"] = "missing"
        } else if name?.isEmpty == false {
            result["nameDisclosure"] = "nonempty"
        } else {
            result["nameDisclosure"] = "empty-or-non-string"
        }
        return result
    }

    private func frameRecord(_ frame: CGRect) -> [String: CGFloat] {
        ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height]
    }

    private func displayRecords() -> [[String: Any]] {
        var count: UInt32 = 0
        let countResult = CGGetActiveDisplayList(0, nil, &count)
        guard countResult == .success else { return [["error": Int(countResult.rawValue)]] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let readResult = ids.withUnsafeMutableBufferPointer { CGGetActiveDisplayList(count, $0.baseAddress, &count) }
        guard readResult == .success else { return [["error": Int(readResult.rawValue)]] }
        return ids.prefix(Int(count)).map { ["displayID": $0, "cgBounds": frameRecord(CGDisplayBounds($0))] }
    }

    private func emit(_ record: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([0x0A]))
        } catch {
            FileHandle.standardError.write(Data("Probe JSON encoding failed: \(error)\n".utf8))
            removeItem()
            NSApp.terminate(nil)
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let probe = StatusWindowProbe()
    application.delegate = probe
    withExtendedLifetime(probe) { application.run() }
}
