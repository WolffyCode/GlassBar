import AppKit
import ApplicationServices
import GlassBarCore

/// Reads and presses the menus of status items: the menu an item exposes, which is never opened for it, and the
/// right-click menu an app has open for one of its items.
extension AccessibilityClient {
    /// Where a menu is read and pressed. Everything else about menus is the same for both.
    enum MenuHost {
        /// The menu a status item exposes through Accessibility while it is closed.
        case statusItem(BarItem, apps: [NSRunningApplication])
        /// The menu an app has open right now, such as the one a right click on its item opened.
        case openMenu(pid: pid_t)
    }

    /// Everything a click on a panel icon asks of other apps. It is separate from `queue`, so that a slow
    /// inventory read cannot delay a click.
    static let interactionQueue = DispatchQueue(label: "com.wolffycode.glassbar.interaction", qos: .userInteractive)
    /// Far beyond any real menu; they only stop a broken app from keeping a click waiting for ever.
    private static let maximumRows = 2000
    private static let maximumDepth = 8
    /// The first titles of a menu go into the trace, enough to tell whose menu it was.
    private static let tracedTitleCount = 4
    private static let readTimeout: Float = 0.5
    /// The app answers a press only once the action has returned, and an action that runs a dialog returns
    /// only when the dialog closes. Waiting longer would only keep the panel up over that dialog.
    private static let pressTimeout: Float = 0.5
    private static let switchSubrole = "AXSwitch"
    private static let switchedOnValue = 1
    private static let rowAttributes = [
        kAXTitleAttribute, kAXEnabledAttribute, kAXChildrenAttribute, kAXMenuItemMarkCharAttribute,
        kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute,
        kAXMenuItemPrimaryUIElementAttribute,
    ]

    /// Apps such as Tailscale rebuild their menu while it is read; reading it again from the item helps.
    private static let rebuildAttemptLimit = 3
    private static let rebuildPause: TimeInterval = 0.05

    private enum MenuReadError: Error {
        /// The item, or the open menu, is not there any more.
        case hostGone
        /// The app replaced the menu, or part of it, during the read.
        case rebuilt
        case unanswered(AXError)
        case tooLarge

        init(_ result: AXError) {
            self = result == .invalidUIElement ? .rebuilt : .unanswered(result)
        }
    }

    func readMenu(in host: MenuHost) async -> MenuReading {
        await withCheckedContinuation { continuation in
            Self.interactionQueue.async { continuation.resume(returning: Self.menuReading(in: host)) }
        }
    }

    /// Presses a row of the menu. Returns why it could not, or nil once the app accepted the press.
    func press(_ action: MenuAction, in host: MenuHost) async -> String? {
        await withCheckedContinuation { continuation in
            Self.interactionQueue.async { continuation.resume(returning: Self.perform(action, in: host)) }
        }
    }

    /// Closes the menu the app has open, as Escape would. Returns whether the app accepted that.
    func cancelOpenMenu(pid: pid_t) async -> Bool {
        await withCheckedContinuation { continuation in
            Self.interactionQueue.async {
                guard let menu = try? Self.menu(in: .openMenu(pid: pid)) else {
                    continuation.resume(returning: false)
                    return
                }
                AXUIElementSetMessagingTimeout(menu, Self.pressTimeout)
                continuation.resume(returning: AXUIElementPerformAction(menu, kAXCancelAction as CFString) == .success)
            }
        }
    }

    /// A menu the app rebuilds during the read is read again from where it is, a few times at most.
    private static func menuReading(in host: MenuHost) -> MenuReading {
        let label = label(of: host)
        for attempt in 1...rebuildAttemptLimit {
            do {
                guard let menu = try menu(in: host) else {
                    Log.panel.info("menu of \(label): none")
                    return .noMenu
                }
                var remainingRows = maximumRows
                let rows = try snapshots(of: menu, depth: 0, remainingRows: &remainingRows)
                let titles = rows.prefix(tracedTitleCount).map { $0.title.isEmpty ? ($0.customRow?.text ?? "") : $0.title }
                let unreadable = rows.filter(\.isUnreadable).count
                Log.panel.info("menu of \(label): \(rows.count) rows, \(unreadable) unreadable, attempt \(attempt), first \(titles)")
                return .menu(rows)
            } catch MenuReadError.hostGone {
                return .failed(goneMessage(of: host))
            } catch MenuReadError.rebuilt {
                Log.panel.info("menu of \(label) was rebuilt during read attempt \(attempt)")
                Thread.sleep(forTimeInterval: rebuildPause)
            } catch MenuReadError.unanswered(let result) {
                Log.panel.info("menu of \(label) unanswered: Accessibility error \(result.rawValue)")
                return .failed("应用没有回应菜单读取，请稍后再点。")
            } catch {
                Log.panel.info("menu of \(label) too large to read: \(error)")
                return .failed("菜单过大，无法读取。")
            }
        }
        return .failed("这个菜单一直在变化，暂时读不出来，请稍后再点。")
    }

    /// A row the app does not answer for is kept as an unreadable placeholder, so the other rows keep their
    /// positions and the menu still opens. A rebuilt menu makes every row stale, so that ends the read.
    private static func snapshots(of menu: AXUIElement, depth: Int, remainingRows: inout Int) throws -> [MenuEntrySnapshot] {
        var result: [MenuEntrySnapshot] = []
        for row in try children(of: menu, timeout: readTimeout) {
            remainingRows -= 1
            guard remainingRows >= 0, depth < maximumDepth else { throw MenuReadError.tooLarge }
            do {
                result.append(try snapshot(of: row, depth: depth, remainingRows: &remainingRows))
            } catch MenuReadError.unanswered(let rowResult) {
                Log.panel.info("menu row \(result.count) at depth \(depth) unreadable: Accessibility error \(rowResult.rawValue)")
                result.append(.unreadable)
            }
        }
        return result
    }

    private static func snapshot(of row: AXUIElement, depth: Int, remainingRows: inout Int) throws -> MenuEntrySnapshot {
        let attributes = try attributes(of: row, rowAttributes)
        let rowChildren = attributes[kAXChildrenAttribute] as? [AXUIElement] ?? []
        var submenu: [MenuEntrySnapshot]?
        var customRow: MenuEntrySnapshot.CustomRow?
        if let submenuElement = menuChild(of: rowChildren) {
            submenu = try snapshots(of: submenuElement, depth: depth + 1, remainingRows: &remainingRows)
        } else if !rowChildren.isEmpty {
            customRow = self.customRow(containing: rowChildren)
        }
        // An alternate row names the row it stands in for; an ordinary row names itself.
        let primary = attributes[kAXMenuItemPrimaryUIElementAttribute]
        let isAlternate = primary.map { !CFEqual($0, row) } ?? false
        return MenuEntrySnapshot(
            title: attributes[kAXTitleAttribute] as? String ?? "",
            isEnabled: attributes[kAXEnabledAttribute] as? Bool ?? false,
            markCharacter: attributes[kAXMenuItemMarkCharAttribute] as? String,
            commandCharacter: attributes[kAXMenuItemCmdCharAttribute] as? String,
            commandModifiers: attributes[kAXMenuItemCmdModifiersAttribute] as? Int,
            commandVirtualKey: attributes[kAXMenuItemCmdVirtualKeyAttribute] as? Int,
            isAlternate: isAlternate,
            submenu: submenu,
            customRow: customRow
        )
    }

    private static func customRow(containing views: [AXUIElement]) -> MenuEntrySnapshot.CustomRow {
        var texts: [String] = []
        var control: MenuEntrySnapshot.CustomRow.Control?
        for (index, view) in views.enumerated() {
            AXUIElementSetMessagingTimeout(view, readTimeout)
            let role = value(view, kAXRoleAttribute) as? String
            if role == kAXStaticTextRole, let text = value(view, kAXValueAttribute) as? String {
                texts.append(text)
            }
            guard control == nil, actionNames(of: view).contains(kAXPressAction) else { continue }
            let isToggle = role == kAXCheckBoxRole || value(view, kAXSubroleAttribute) as? String == switchSubrole
            let isOn = isToggle ? (value(view, kAXValueAttribute) as? Int) == switchedOnValue : nil
            control = MenuEntrySnapshot.CustomRow.Control(childIndex: index, isOn: isOn)
        }
        return MenuEntrySnapshot.CustomRow(text: texts.joined(separator: " "), control: control)
    }

    /// Walks the menu again instead of keeping elements from the read: apps rebuild menus at any time, and
    /// the row is pressed only if it still carries the title the user chose.
    private static func perform(_ action: MenuAction, in host: MenuHost) -> String? {
        let changed = "菜单内容已经变化，未执行。请重新打开菜单。"
        guard let menu = try? Self.menu(in: host) else { return "图标或它的菜单已经不在了，未执行。" }
        guard let row = row(at: action.rowPath, in: menu),
              (value(row, kAXTitleAttribute) as? String ?? "") == action.rowTitle else { return changed }
        var target = row
        if let controlIndex = action.controlIndex {
            let views = childElements(of: row)
            guard views.indices.contains(controlIndex) else { return changed }
            target = views[controlIndex]
        }
        guard (value(target, kAXEnabledAttribute) as? Bool) != false else { return "这个菜单项现在不可用，未执行。" }
        AXUIElementSetMessagingTimeout(target, pressTimeout)
        let result = AXUIElementPerformAction(target, kAXPressAction as CFString)
        switch result {
        case .success:
            return nil
        case .cannotComplete:
            // The request was delivered; a reply that is late means the action is still running, typically a dialog.
            Log.panel.info("press of row \(action.rowPath) in \(label(of: host)) delivered; the app is still busy with it")
            return nil
        default:
            return "应用没有接受这个操作（辅助功能错误 \(result.rawValue)）。"
        }
    }

    /// The menu itself; nil when the host has none. Throws `hostGone` when the item or the app is gone.
    private static func menu(in host: MenuHost) throws -> AXUIElement? {
        switch host {
        case .statusItem(let item, let apps):
            guard let element = statusElement(of: item, apps: apps) else { throw MenuReadError.hostGone }
            return menuChild(of: try children(of: element, timeout: readTimeout))
        case .openMenu(let pid):
            let application = AXUIElementCreateApplication(pid)
            return menuChild(of: try children(of: application, timeout: readTimeout)) ?? openMenu(around: application)
        }
    }

    /// An open menu the app does not list among its children is still where its keyboard focus is: the focused
    /// row, inside the menu, inside any submenus' rows, up to the top menu.
    private static func openMenu(around application: AXUIElement) -> AXUIElement? {
        guard let focused = value(application, kAXFocusedUIElementAttribute) else { return nil }
        var element = focused as! AXUIElement
        var topMenu: AXUIElement?
        for _ in 0..<(maximumDepth * 2) {
            let role = value(element, kAXRoleAttribute) as? String
            if role == kAXMenuRole { topMenu = element }
            guard role == kAXMenuRole || role == kAXMenuItemRole, let parent = value(element, kAXParentAttribute) else { break }
            element = parent as! AXUIElement
        }
        return topMenu
    }

    private static func label(of host: MenuHost) -> String {
        switch host {
        case .statusItem(let item, _): return "\(item.bundleID)#\(item.id.slot)"
        case .openMenu(let pid): return "open menu of pid=\(pid)"
        }
    }

    private static func goneMessage(of host: MenuHost) -> String {
        switch host {
        case .statusItem: return "图标已经离开菜单栏或被应用重建，请重新打开面板。"
        case .openMenu: return "应用的右键菜单已经关闭，请重新点击。"
        }
    }

    private static func row(at path: [Int], in menu: AXUIElement) -> AXUIElement? {
        var currentMenu: AXUIElement? = menu
        var row: AXUIElement?
        for index in path {
            guard let openMenu = currentMenu else { return nil }
            let rows = childElements(of: openMenu)
            guard rows.indices.contains(index) else { return nil }
            row = rows[index]
            currentMenu = menuChild(of: childElements(of: rows[index]))
        }
        return row
    }

    /// The element of exactly the status item that was identified, not whatever now sits at its slot.
    static func statusElement(of item: BarItem, apps: [NSRunningApplication]) -> AXUIElement? {
        for app in apps where app.bundleIdentifier == item.bundleID {
            guard let element = itemElement(pid: app.processIdentifier, slot: item.id.slot),
                  let raw = readRawItem(element, bundleID: item.bundleID, appName: item.appName, slot: item.id.slot),
                  raw.instanceID == item.instanceID else { continue }
            return element
        }
        return nil
    }

    private static func menuChild(of elements: [AXUIElement]) -> AXUIElement? {
        elements.first { (value($0, kAXRoleAttribute) as? String) == kAXMenuRole }
    }

    /// An element without children reports no value; every other error means the read cannot be trusted.
    private static func children(of element: AXUIElement, timeout: Float) throws -> [AXUIElement] {
        AXUIElementSetMessagingTimeout(element, timeout)
        var raw: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw)
        switch result {
        case .success:
            return raw as? [AXUIElement] ?? []
        case .noValue, .attributeUnsupported:
            return []
        default:
            throw MenuReadError(result)
        }
    }

    private static func childElements(of element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    /// Several attributes in one round trip; the ones the element lacks are left out.
    private static func attributes(of element: AXUIElement, _ names: [String]) throws -> [String: AnyObject] {
        AXUIElementSetMessagingTimeout(element, readTimeout)
        var raw: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(), &raw)
        guard result == .success, let values = raw as [AnyObject]?, values.count == names.count else {
            throw MenuReadError(result == .success ? .failure : result)
        }
        let present = zip(names, values).filter { _, value in !isMissingValue(value) }
        return Dictionary(present, uniquingKeysWith: { first, _ in first })
    }

    private static func isMissingValue(_ value: AnyObject) -> Bool {
        if value is NSNull { return true }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return false }
        return AXValueGetType(value as! AXValue) == .axError
    }

    private static func actionNames(of element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }
}
