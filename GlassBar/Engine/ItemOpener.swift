import AppKit
import GlassBarCore

/// Carries out one click on a panel icon, the same way for every app; only what the item exposes decides the
/// path. An item that exposes its menu gets it shown under the icon and driven entirely through Accessibility:
/// nothing moves, and the menu bar is left alone. An item without one is pressed where it is on a left click,
/// and the window it opens is brought under the icon; on a right click, the menu its app opens for a right click
/// is shown under the icon instead (`ItemContextMenu`). Only a menu that is empty until it opens is clicked in
/// the menu bar, when the user asks.
@MainActor
final class ItemOpener {
    enum Outcome {
        case completed
        case dismissed
        /// The menu was closed by pressing another panel icon, which is to open now.
        case switched(ItemKey, ItemMouseButton)
        case failed(ItemPressFailure)
    }

    /// What a click was made with, carried through the asynchronous steps.
    struct Request {
        let item: BarItem
        let button: ItemMouseButton
        let displayID: UInt32
        let engine: SeparatorEngine
        let panel: PanelController
        /// The separator and toggle as last read; a right click is made only while their menu bar is shown.
        let controls: ControlWindows?
    }

    private static let actionDeliveryLimit: TimeInterval = 0.5
    private static let actionDeliveryPoll: UInt64 = 20_000_000
    private let client = AccessibilityClient.shared
    private var task: Task<Void, Never>?
    private var shownMenu: NSMenu?
    private var popupSession: ItemPopupSession?
    private var unreadableMenus = UnreadableMenuMemory()
    /// Only the latest click reports; whatever an earlier one still finishes is dropped.
    private var clickNumber = 0

    /// Opens what the click asks for. Whatever the previous click opened is closed first, so that pressing
    /// another icon switches over in one click.
    func open(_ request: Request, completion: @escaping (Outcome) -> Void) {
        closePrevious()
        clickNumber += 1
        let number = clickNumber
        let completion: (Outcome) -> Void = { [weak self] outcome in
            guard self?.clickNumber == number else { return }
            completion(outcome)
        }
        task = Task { [weak self] in
            guard let self else { return }
            let startedAt = Date()
            let reading = await client.readMenu(in: .statusItem(request.item, apps: NSWorkspace.shared.runningApplications))
            guard !Task.isCancelled else { return }
            let route = ItemClickRoute(reading, button: request.button)
            trace(request, "menu read in \(Int(Date().timeIntervalSince(startedAt) * 1000))ms route=\(Self.summary(of: route))")
            switch route {
            case .pressInPlace:
                pressInPlace(request, completion: completion)
            case .contextMenuByClick:
                await showContextMenu(for: request, completion: completion)
            case .panelMenu(let entries):
                let host = AccessibilityClient.MenuHost.statusItem(request.item, apps: NSWorkspace.shared.runningApplications)
                await showMenu(entries, for: request, completion: completion) { [client] action in
                    await client.press(action, in: host)
                }
            case .emptyMenu:
                await offerOriginalMenu(for: request, completion: completion)
            case .fail(let reason):
                completion(.failed(.menuUnavailable(reason)))
            }
        }
    }

    func cancel() {
        clickNumber += 1
        task?.cancel()
        task = nil
        shownMenu?.cancelTracking()
        popupSession?.cancel()
        popupSession = nil
        ItemPressSession.cancelActive()
    }

    private func closePrevious() {
        task?.cancel()
        task = nil
        popupSession?.dismiss()
        popupSession = nil
        ItemPressSession.cancelActive()
    }

    /// Closes what the last click opened, as a second click on it would. Menus close by themselves.
    func dismiss() {
        popupSession?.dismiss()
    }

    /// Whether a click at this point, in top-left-origin screen coordinates, went to the window the last click opened.
    func ownsClick(at point: CGPoint) -> Bool {
        popupSession?.contains(point) ?? false
    }

    /// - Parameter press: Presses the chosen row wherever the menu lives; returns why it could not.
    private func showMenu(_ entries: [PanelMenuEntry], for request: Request, completion: (Outcome) -> Void,
                          press: (MenuAction) async -> String?) async {
        var chosen: MenuAction?
        let menu = PanelMenuBuilder.menu(entries) { chosen = $0 }
        let end = await track(menu, under: request)
        if end == .chosen {
            await waitForAction { chosen != nil }
        }
        guard !Task.isCancelled else { return }
        guard let end else {
            completion(.failed(.menuUnavailable("面板图标已经变化，请重新点击。")))
            return
        }
        guard end == .chosen else {
            report(end, of: request, completion: completion)
            return
        }
        guard let chosen else {
            completion(.failed(.menuActionFailed("没有收到所选的菜单项，未执行。")))
            return
        }
        let failure = await press(chosen)
        trace(request, "pressed row=\(chosen.rowPath) control=\(String(describing: chosen.controlIndex)) failure=\(failure ?? "none")")
        guard !Task.isCancelled else { return }
        completion(failure.map { .failed(.menuActionFailed($0)) } ?? .completed)
    }

    /// The app's own right-click menu, mirrored under the icon. Opening it is not tied to this click's task: once
    /// the app's menu may be open it is always closed again, even when another click cancels this one. A menu that
    /// cannot be read leaves the click without effect, as an item without a right-click menu does.
    private func showContextMenu(for request: Request, completion: @escaping (Outcome) -> Void) async {
        let item = request.item
        guard !unreadableMenus.isConfirmedUnreadable(item.instanceID) else {
            trace(request, "the app's right-click menu was found unreadable before; not opened again")
            completion(.dismissed)
            return
        }
        let controls = request.controls
        let displayID = request.displayID
        let reading = await Task { await ItemContextMenu.read(item, controls: controls, displayID: displayID) }.value
        let entries: [PanelMenuEntry]
        switch reading {
        case .nothingOpened:
            guard !Task.isCancelled else { return }
            trace(request, "the app opened no right-click menu; nothing shown")
            completion(.dismissed)
            return
        case .unreadable:
            unreadableMenus.record(isReadable: false, instance: item.instanceID)
            guard !Task.isCancelled else { return }
            trace(request, "the app's right-click menu cannot be read; closed, nothing shown")
            completion(.dismissed)
            return
        case .failed(let reason):
            guard !Task.isCancelled else { return }
            completion(.failed(.menuUnavailable(reason)))
            return
        case .menu(let snapshots):
            unreadableMenus.record(isReadable: true, instance: item.instanceID)
            guard !Task.isCancelled else { return }
            entries = PanelMenuEntry.entries(from: snapshots)
        }
        guard !entries.isEmpty else {
            trace(request, "the app's right-click menu has nothing to show")
            completion(.dismissed)
            return
        }
        await showMenu(entries, for: request, completion: completion) { action in
            await Task { await ItemContextMenu.press(action, of: item, controls: controls, displayID: displayID) }.value
        }
    }

    private func offerOriginalMenu(for request: Request, completion: @escaping (Outcome) -> Void) async {
        var wantsOriginal = false
        let menu = PanelMenuBuilder.emptyMenu { wantsOriginal = true }
        let end = await track(menu, under: request)
        if end == .chosen {
            await waitForAction { wantsOriginal }
        }
        guard !Task.isCancelled else { return }
        guard let end else {
            completion(.failed(.menuUnavailable("面板图标已经变化，请重新点击。")))
            return
        }
        guard end == .chosen, wantsOriginal else {
            report(end, of: request, completion: completion)
            return
        }
        clickStatusItem(request, completion: completion)
    }

    /// A menu that closed without a choice: dismissed, or switched to the icon that was pressed to close it.
    private func report(_ end: PanelController.MenuEnd, of request: Request, completion: (Outcome) -> Void) {
        if case .dismissedByPress(let key, let button) = end {
            trace(request, "menu closed by pressing \(key.bundleID)#\(key.slot) button=\(button.rawValue)")
            completion(.switched(key, button))
            return
        }
        trace(request, "menu dismissed")
        completion(.dismissed)
    }

    private func pressInPlace(_ request: Request, completion: @escaping (Outcome) -> Void) {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == request.item.bundleID }) else {
            completion(.failed(.disappeared))
            return
        }
        let panel = request.panel
        let key = request.item.id
        let number = clickNumber
        let session = ItemPopupSession(item: request.item, pid: app.processIdentifier, anchor: { panel.popupAnchor(under: key) }) { [weak self] outcome in
            if self?.clickNumber == number { self?.popupSession = nil }
            completion(outcome)
        }
        popupSession = session
        session.start()
    }

    private func clickStatusItem(_ request: Request, completion: @escaping (Outcome) -> Void) {
        ItemPressSession.begin(item: request.item, button: request.button, displayID: request.displayID, engine: request.engine) { failure in
            completion(failure.map { .failed($0) } ?? .completed)
        }
    }

    /// Menu tracking runs its own event loop. It is started from the run loop rather than from inside this
    /// main queue job, so that the main queue keeps being served while the menu is open.
    private func track(_ menu: NSMenu, under request: Request) async -> PanelController.MenuEnd? {
        shownMenu = menu
        let escapeTap = MenuEscapeTap { menu.cancelTracking() }
        defer {
            escapeTap?.stop()
            shownMenu = nil
        }
        let panel = request.panel
        let key = request.item.id
        let startedAt = Date()
        let end = await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { continuation.resume(returning: panel.popUp(menu, under: key)) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        trace(request, "menu tracking ended after \(Int(Date().timeIntervalSince(startedAt) * 1000))ms end=\(String(describing: end))")
        return end
    }

    /// AppKit may report that an entry was chosen slightly before it runs that entry's action.
    private func waitForAction(_ hasRun: () -> Bool) async {
        let startedAt = Date()
        while !hasRun(), Date().timeIntervalSince(startedAt) < Self.actionDeliveryLimit {
            do {
                try await Task.sleep(nanoseconds: Self.actionDeliveryPoll)
            } catch {
                return  // Cancelled: nothing is going to be pressed any more.
            }
        }
    }

    private func trace(_ request: Request, _ message: String) {
        Log.panel.info("open \(request.item.id.bundleID)#\(request.item.id.slot) button=\(request.button.rawValue) \(message)")
    }

    private static func summary(of route: ItemClickRoute) -> String {
        switch route {
        case .panelMenu(let entries): return "panelMenu(\(entries.count) entries)"
        case .emptyMenu: return "emptyMenu"
        case .pressInPlace: return "pressInPlace"
        case .contextMenuByClick: return "contextMenuByClick"
        case .fail(let reason): return "fail(\(reason))"
        }
    }
}
