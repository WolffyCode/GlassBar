import AppKit
import GlassBarCore

/// Keeps an up-to-date inventory of third-party status items.
///
/// Refreshes are event driven (apps launching or quitting, status items appearing or disappearing, explicit
/// requests). Permission notifications trigger bounded rechecks; idle state has no polling timer.
@MainActor
final class MenuBarWatcher {
    /// Called on the main thread whenever a refresh finished.
    var onUpdate: ((Inventory) -> Void)?

    private(set) var displayID = CGMainDisplayID()

    func selectDisplay(_ id: UInt32) {
        guard displayID != id else { return }
        displayID = id
        inventory = Inventory(items: [], timestamp: .distantPast)
        geometryDidChange()
    }

    var controlItems: () -> ControlItems? = { nil }
    private(set) var inventory = Inventory(items: [], timestamp: .distantPast)

    private let client = AccessibilityClient.shared
    private var pendingRefresh: DispatchWorkItem?
    private var refreshState = InventoryRefreshState()
    private var refreshCompletions: [(Inventory) -> Void] = []
    private var trustRevision = 0
    private var observedPIDs: Set<pid_t> = []
    private var started = false
    private var trustRecheck = PermissionRecheckState()
    private var pendingTrustCheck: DispatchWorkItem?
    private var wasTrusted = false
    var onTrustChanged: ((Bool) -> Void)?
    private static let accessibilityNotification = Notification.Name("com.apple.accessibility.api")
    private static let refreshDelay: TimeInterval = 0.3

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(menuBarMayHaveChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(menuBarMayHaveChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(menuBarMayHaveChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuBarMayHaveChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(permissionNotificationReceived),
            name: Self.accessibilityNotification, object: nil, suspensionBehavior: .deliverImmediately)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshTrust), name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(refreshTrust), name: NSWorkspace.didWakeNotification, object: nil)
        refreshTrust()
    }

    @objc private func permissionNotificationReceived() {
        pendingTrustCheck?.cancel()
        pendingTrustCheck = nil
        trustRecheck.notificationReceived()
        refreshTrust()
        scheduleTrustRecheck()
    }

    private func scheduleTrustRecheck() {
        guard let delay = trustRecheck.nextDelay() else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingTrustCheck = nil
            refreshTrust()
            scheduleTrustRecheck()
        }
        pendingTrustCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @objc func refreshTrust() {
        let trusted = client.isTrusted
        guard trusted != wasTrusted else { return }
        wasTrusted = trusted
        pendingTrustCheck?.cancel()
        pendingTrustCheck = nil
        trustRecheck.cancel()
        trustRevision += 1
        refreshState.invalidate()
        refreshCompletions.removeAll()
        inventory = Inventory(items: [], timestamp: .distantPast)
        onTrustChanged?(trusted)
        if trusted { schedulePendingRead() }
    }

    func refreshNow(completion: ((Inventory) -> Void)? = nil) {
        refreshTrust()
        if let completion { refreshCompletions.append(completion) }
        refreshState.request()
        schedulePendingRead()
    }

    func geometryDidChange() {
        refreshState.invalidate()
        pendingRefresh?.cancel()
        pendingRefresh = nil
        schedulePendingRead()
    }

    @objc private func menuBarMayHaveChanged() {
        refreshNow()
    }

    /// An item off every menu bar gives no notice when it comes back; an app coming to the front is when that
    /// usually happens, so the menu bar is read again then, and only while such an item exists. Nothing polls.
    @objc private func applicationActivated() {
        refreshTrust()
        guard !inventory.itemsOffMenuBar.isEmpty else { return }
        refreshNow()
    }

    private func schedulePendingRead() {
        guard wasTrusted, refreshState.hasPendingRead, !refreshState.isReading,
              pendingRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingRefresh = nil
            self?.read()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.refreshDelay, execute: work)
    }

    private func read() {
        guard client.isTrusted else {
            refreshTrust()
            return
        }
        guard let ticket = refreshState.beginRead() else { return }
        let controlsBeforeRead = controlItems()
        let completions = refreshCompletions
        refreshCompletions.removeAll()
        let permissionRevision = trustRevision
        let apps = NSWorkspace.shared.runningApplications
        let client = self.client
        let displayID = self.displayID
        client.queue.async {
            let inventory = client.readInventory(apps: apps, controls: controlsBeforeRead, displayID: displayID)
            DispatchQueue.main.async {
                // GlassBar's items moving during the read means the menu bar was still being laid out.
                if controlsBeforeRead != self.controlItems() { self.refreshState.invalidate() }
                let canDeliver = self.refreshState.completeRead(ticket)
                self.refreshTrust()
                guard permissionRevision == self.trustRevision, self.wasTrusted else {
                    self.schedulePendingRead()
                    return
                }
                let isAccepted = canDeliver && self.refreshState.accepts(inventory, replacing: self.inventory)
                if isAccepted {
                    self.deliver(inventory, apps: apps)
                }
                if isAccepted, self.refreshState.isCurrent(ticket) {
                    completions.forEach { $0(inventory) }
                } else {
                    self.refreshCompletions.insert(contentsOf: completions, at: 0)
                }
                self.schedulePendingRead()
            }
        }
    }

    private func deliver(_ inventory: Inventory, apps: [NSRunningApplication]) {
        let previous = self.inventory.items.map(\.id)
        self.inventory = inventory
        observeNewApps(in: inventory, apps: apps)
        if previous != inventory.items.map(\.id) {
            Log.accessibility.info("inventory \(inventory.items.count) items: \(inventory.items.map { "\($0.appName) \($0.positionState) x=\($0.frame?.minX ?? -1) y=\($0.frame?.minY ?? -1)" }.joined(separator: " | "))")
        }
        onUpdate?(inventory)
    }

    /// Watches the menu bar extras of every app that owns an item, so later changes trigger a refresh.
    private func observeNewApps(in inventory: Inventory, apps: [NSRunningApplication]) {
        let pidsByBundle = Dictionary(apps.compactMap { app in app.bundleIdentifier.map { ($0, app.processIdentifier) } }, uniquingKeysWith: { first, _ in first })
        let changes = ["AXUIElementCreated", "AXUIElementDestroyed"]
        for bundleID in Set(inventory.items.map(\.bundleID)) {
            guard let pid = pidsByBundle[bundleID], !observedPIDs.contains(pid) else { continue }
            observedPIDs.insert(pid)
            client.queue.async { [weak self] in
                let ok = self?.client.observeExtrasMenuBar(pid: pid, notifications: changes) { _ in
                    DispatchQueue.main.async { self?.refreshNow() }
                } ?? false
                if !ok { Log.accessibility.info("could not observe menu bar changes of \(bundleID)") }
            }
        }
    }
}
