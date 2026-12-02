import AppKit
import GlassBarCore
import GlassBarPanel

/// Wires the engine, the item inventory, the panel, the pointer and the settings together,
/// and carries out the commands of the interaction state machine.
@MainActor
final class AppCoordinator {
    private var selectedDisplayID = CGMainDisplayID()
    private var menuBarTrackingFrame: CGRect?
    private var clickedAnchor: CGRect?
    private let store = SettingsStore()
    private let status = StatusModel()
    private let engine = SeparatorEngine()
    private let moves: MoveScheduler
    private let watcher = MenuBarWatcher()
    private let pointerMonitor = PointerMonitor()
    private let icons = IconProvider()
    private let opener = ItemOpener()
    private let updater = AppUpdater()
    private let panel: PanelController
    private let settingsWindow = SingleWindowController(title: SettingsRootView.windowTitle, size: SettingsRootView.windowSize, hasGlassBackground: true)
    private let onboardingWindow = SingleWindowController(title: "GlassBar", size: NSSize(width: 460, height: 340))
    private var interaction: InteractionCoordinator
    private var tickTimer: Timer?
    /// Whether the master switch was on the last time settings were applied.
    private var isEnabled = true
    private var isEditingMenuBar = false
    private var dragRevision = 0
    private static let dragSettleDelay: TimeInterval = 0.3
    private static let launchWindowCheckDelay: TimeInterval = 1

    private var runtimeState: RuntimeState = .loadingInventory

    init() {
        let settings = store.settings
        interaction = InteractionCoordinator(options: settings.panel.timing)
        panel = PanelController(style: Self.panelStyle(for: settings))
        moves = MoveScheduler(engine: engine)
    }

    func start() {
        watcher.controlItems = { [weak self] in self?.engine.controlItems }
        engine.onLayoutChanged = { [weak self] in self?.watcher.geometryDidChange() }
        engine.onToggleClicked = { [weak self] id in self?.toggle(on: id) }
        engine.onToggleRightClicked = { [weak self] id in self?.showToggleMenu(on: id) }
        panel.onItemPressed = { [weak self] key, button in self?.send(.itemPressed(key, button)) }
        panel.onStyleChanged = { [weak self] in self?.renderPanel() }
        pointerMonitor.menuBarFrame = { [weak self] in self?.menuBarTrackingFrame }
        pointerMonitor.menuBarDisplayID = { [weak self] point in self?.menuBarDisplayID(at: point) }
        pointerMonitor.panelFrame = { [weak self] in self?.panel.frame }
        pointerMonitor.onSignal = { [weak self] signal in self?.handle(signal) }
        store.onChange = { [weak self] settings in self?.apply(settings) }
        watcher.onUpdate = { [weak self] inventory in self?.inventoryDidChange(inventory) }
        moves.currentInventory = { [weak self] in self?.watcher.inventory ?? Inventory(items: [], timestamp: .distantPast) }
        moves.currentDisplayID = { [weak self] in self?.selectedDisplayID ?? CGMainDisplayID() }
        moves.canCollapse = { [weak self] in self?.runtimeState == .running }
        moves.onChange = { [weak self] in self?.refreshLayout() }
        moves.onMoveFinished = { [weak self] in self?.watcher.refreshNow() }

        watcher.onTrustChanged = { [weak self] _ in
            guard let self else { return }
            publish(\.inventory, watcher.inventory)
            updateRuntime()
            refreshLayout()
        }
        apply(store.settings)
        status.refreshPermissions()

        watcher.start()
        pointerMonitor.start()
        updater.start()
        let settings = store.settings
        Log.app.info("started; settings: autoCollapse=\(settings.panel.autoCollapse) iconSize=\(settings.appearance.iconSize) material=\(settings.appearance.material.rawValue); collapsed separator length \(engine.collapsedLength)")
    }

    private static func panelStyle(for settings: AppSettings) -> PanelStyle {
        var style = PanelStyle()
        style.metrics = settings.appearance.metrics
        style.highlightEnabled = settings.appearance.hoverHighlight
        return style
    }

    // MARK: Settings

    private func apply(_ settings: AppSettings) {
        interaction.options = settings.panel.timing
        panel.apply(metrics: settings.appearance.metrics, material: settings.appearance.material, highlight: settings.appearance.hoverHighlight)
        NSApp.setActivationPolicy(settings.general.showsInDock ? .regular : .accessory)

        isEnabled = settings.general.isEnabled
        updateRuntime()
    }

    private func updateRuntime() {
        publish(\.isTrusted, AccessibilityClient.shared.isTrusted)
        let next = RuntimeState.evaluate(isEnabled: isEnabled, isTrusted: status.isTrusted,
                                         hasInventory: watcher.inventory.timestamp != .distantPast,
                                         isEngineSupported: status.isEngineSupported)
        publish(\.runtimeState, next)
        let hasRuntimeWarning = next == .permissionRequired || next == .unsupportedSystem
        // Only the running state marks the toggle; a failed click is explained in the panel.
        engine.setWarning(hasRuntimeWarning ? next.message : nil)
        guard next != runtimeState else { return }
        runtimeState = next
        if next == .running {
            engine.collapse()
        } else {
            moves.cancelAll()
            opener.cancel()
            dragRevision += 1
            isEditingMenuBar = false
            interaction = InteractionCoordinator(options: store.settings.panel.timing)
            publish(\.lastPressFailure, nil)
            followPanelPhase()
            panel.hide(animated: false)
            engine.reveal(length: 0)
        }
    }

    /// The window GlassBar opens by itself once it has started: none when macOS or the updater started it.
    func showLaunchWindow(for start: LaunchWindow.Start) {
        let needsPermission = !status.isTrusted
        let window = LaunchWindow.atLaunch(start, needsPermission: needsPermission)
        switch window {
        case .onboarding: showOnboarding()
        case .settings: openSettings()
        case .none: break
        }
        Log.app.notice("launch window: \(window) (started \(start), needs permission=\(needsPermission)); "
                       + "settings shown=\(settingsWindow.isVisible), onboarding shown=\(onboardingWindow.isVisible), active=\(NSApp.isActive)")
        // Once, to tell a window that was never shown from one something took away again.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.launchWindowCheckDelay) { [weak self] in
            guard let self else { return }
            Log.app.notice("launch window a second later: settings shown=\(settingsWindow.isVisible), "
                           + "onboarding shown=\(onboardingWindow.isVisible), active=\(NSApp.isActive)")
        }
    }

    /// Without the Accessibility permission GlassBar cannot work; this walks the user through granting it.
    private func showOnboarding() {
        onboardingWindow.show(rootView: OnboardingView(status: status, onFinish: { [weak self] in
            self?.onboardingWindow.close()
            self?.openSettings()
        }))
    }

    private func showToggleMenu(on displayID: UInt32) {
        selectDisplay(displayID)
        let menu = NSMenu()
        let settingsItem = menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(.separator())
        let quitItem = menu.addItem(withTitle: "退出 GlassBar", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        engine.showMenu(menu)
    }

    /// Also what opening GlassBar again does while it runs, from the Dock, Finder or Launchpad.
    @objc func openSettings() {
        // What settings lists is read afresh when it opens, including items that came back to the menu bar.
        watcher.refreshNow()
        let actions = SettingsActions(setCollapsed: { [weak self] value, key in self?.setCollapsed(value, for: key) },
                                      move: { [weak self] key, placement in self?.move(key, to: placement) },
                                      cancelQueuedMoves: { [weak self] in self?.moves.cancelQueued() })
        settingsWindow.show(rootView: SettingsRootView(store: store, status: status, updater: updater, icons: icons, actions: actions))
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func setCollapsed(_ collapsed: Bool, for key: ItemKey) {
        move(key, to: .standard(collapsed: collapsed))
    }

    private func move(_ key: ItemKey, to placement: MovePlacement) {
        moves.request(key, placement: placement, isCollapsedNow: status.itemStates[key]?.isCollapsed)
    }

    private func selectDisplay(_ displayID: UInt32) {
        Log.panel.info("select display=\(displayID) pointer=\(NSEvent.mouseLocation)")
        if selectedDisplayID != displayID {
            moves.cancelAll()
            opener.cancel()
            interaction = InteractionCoordinator(options: store.settings.panel.timing)
            panel.hide(animated: false)
            selectedDisplayID = displayID
            status.selectedDisplayID = displayID
            engine.selectedDisplayID = displayID
            watcher.selectDisplay(displayID)
            publish(\.inventory, watcher.inventory)
            publish(\.lastPressFailure, nil)
            refreshLayout()
        }
        menuBarTrackingFrame = nil
        clickedAnchor = nil
        if let geometry = AccessibilityClient.menuBarGeometry(displayID: displayID) {
            let band = geometry.appKitFrame(from: geometry.menuBarBand)
            menuBarTrackingFrame = band
            clickedAnchor = CGRect(x: NSEvent.mouseLocation.x, y: band.minY, width: 0, height: band.height)
        }
        watcher.refreshNow()
    }

    private func menuBarDisplayID(at point: CGPoint) -> UInt32? {
        let displayID = AccessibilityClient.menuBarGeometries()
            .first { $0.isMenuBarVisible && $0.menuBarBand.contains(point) }?.display.id
        Log.panel.info("⌘ press point=\(point) menuBarDisplay=\(String(describing: displayID))")
        return displayID
    }

    private func toggle(on displayID: UInt32) {
        selectDisplay(displayID)
        send(.toggleClicked)
    }

    // MARK: Events

    private func handle(_ signal: PointerMonitor.Signal) {
        switch signal {
        case .beganMenuBarDrag(let displayID): beginMenuBarDrag(on: displayID)
        case .endedMenuBarDrag(let result): finishMenuBarDrag(result)
        case .enteredMenuBar: send(.pointerEnteredMenuBar)
        case .leftMenuBar: send(.pointerLeftMenuBar)
        case .enteredPanel: send(.pointerEnteredPanel)
        case .leftPanel: send(.pointerLeftPanel)
        case .clickedOutside(let point):
            // Working in the window a pressed item opened is not a click outside it.
            if let point, opener.ownsClick(at: point) { return }
            send(.clickedOutside)
        }
    }

    private func beginMenuBarDrag(on displayID: UInt32) {
        let isItemMenuOpen: Bool
        if case .menuOpen = interaction.phase { isItemMenuOpen = true } else { isItemMenuOpen = false }
        let isInputBusy = InputOperations.gate.isBusy
        guard runtimeState == .running, !isItemMenuOpen, !isInputBusy else {
            Log.panel.info("⌘ drag ignored display=\(displayID) runtime=\(runtimeState.rawValue) itemMenuOpen=\(isItemMenuOpen) inputBusy=\(isInputBusy)")
            return
        }
        Log.panel.info("⌘ drag began display=\(displayID)")
        // The rearranged row is read back, and any gap collected, on the display being dragged on.
        selectDisplay(displayID)
        moves.clearFailures()
        dragRevision += 1
        isEditingMenuBar = true
        interaction = InteractionCoordinator(options: store.settings.panel.timing)
        followPanelPhase()
        panel.hide(animated: false)
        // A narrow marker keeps the separator's boundary measurable during native rearrangement.
        engine.reveal(length: SeparatorEngine.editingLength)
    }

    private func finishMenuBarDrag(_ result: MenuBarDragState.Result) {
        guard isEditingMenuBar else { return }
        Log.panel.info("⌘ drag ended display=\(selectedDisplayID) result=\(result)")
        guard result == .moved else {
            isEditingMenuBar = false
            engine.collapse()
            return
        }
        let revision = dragRevision
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dragSettleDelay) { [weak self] in
            guard let self, revision == dragRevision, runtimeState == .running else { return }
            watcher.refreshNow { [weak self] inventory in
                guard let self, revision == dragRevision, runtimeState == .running else { return }
                isEditingMenuBar = false
                engine.collapse()
                refreshLayout()
                // This normalization is part of the user's explicit native drag, never an idle correction.
                for gap in status.layout.requiresCollection { setCollapsed(true, for: gap) }
                watcher.refreshNow()
            }
        }
    }

    private func send(_ event: PanelEvent) {
        watcher.refreshTrust()
        // With the master switch off the panel stays closed; the toggle only opens the menu.
        let canOpenWhileLoading = event == .toggleClicked && isEnabled && status.isTrusted && status.isEngineSupported
        if (runtimeState != .running && !canOpenWhileLoading) || isEditingMenuBar { return }
        let commands = interaction.send(event, at: ProcessInfo.processInfo.systemUptime)
        publish(\.lastPressFailure, interaction.lastPressFailure)
        // Switching to another icon in one click moves the mark with it, since the phase names the new icon.
        if case .menuOpen(let key) = interaction.phase { panel.setActiveItem(key) } else { panel.setActiveItem(nil) }
        applyCommands(commands)
    }

    private func inventoryDidChange(_ inventory: Inventory) {
        publish(\.inventory, inventory)
        // Collapsing the separator after a series discards reads begun before it, so this one is settled.
        if !InputOperations.gate.isBusy { moves.forgetConfirmedPlacements() }
        moves.forgetFailures(exceptFor: Set(inventory.items.map(\.id)))
        updateRuntime()
        // Checked on every settled read, the first one after launch included.
        if let controls = inventory.controls, !controls.areInOrder, !InputOperations.gate.isBusy, runtimeState == .running {
            moves.repairControlOrder()
        }
        refreshLayout()
        if interaction.phase != .closed { renderPanel() }
    }

    /// Every published change redraws whatever settings shows, so only real changes are published.
    private func publish<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<StatusModel, Value>, _ value: Value) {
        guard status[keyPath: keyPath] != value else { return }
        status[keyPath: keyPath] = value
    }

    private func refreshLayout() {
        // While an item is moved or clicked the menu bar is opened up, so its layout says nothing about what is
        // collapsed; the last settled layout stands until it is over.
        let controls = watcher.inventory.controls
        if !InputOperations.gate.isBusy {
            publish(\.layout, MenuBarLayout.resolve(watcher.inventory, toggle: controls?.toggle.frame, separator: controls?.separator.frame))
        }
        let collapsed = Set(status.layout.hidden.map(\.id))
        let visible = Set(status.layout.visible.map(\.id))
        // Two processes of one app produce the same key; the matcher leaves both without a window.
        let itemStates = watcher.inventory.items.map { item in
            let pendingMove = moves.pendingMove(for: item.id)
            let activity: ItemActivity
            if pendingMove != nil { activity = .moving }
            else if let failure = moves.failure(for: item.id) { activity = .failed(failure) }
            else if item.windowID == nil || controls == nil { activity = .unavailable("无法确认本屏图标或分隔符身份，不能移动。") }
            else { activity = .idle }
            let actual: Bool?
            if let confirmed = moves.confirmedPlacement(for: item.id) { actual = confirmed }
            else if collapsed.contains(item.id) { actual = true }
            else if visible.contains(item.id) { actual = false }
            else { actual = nil }
            return (item.id, ItemManagementState(isCollapsed: actual, activity: activity, pendingMove: pendingMove))
        }
        publish(\.itemStates, Dictionary(itemStates, uniquingKeysWith: { first, _ in first }))
        let settledOrder = ItemOrder(hidden: status.layout.hidden.map(\.id), visible: status.layout.visible.map(\.id))
        publish(\.itemOrder, moves.expectedOrder(from: settledOrder))
        publish(\.moveProgress, moves.progress)
    }

    // MARK: Commands

    private func applyCommands(_ commands: [PanelCommand]) {
        for command in commands {
            switch command {
            case .showPanel:
                watcher.refreshNow()
                renderPanel()
            case .hidePanel:
                panel.hide(animated: true)
            case .pressItem(let key, let button):
                press(key, button: button)
            case .endPress:
                if runtimeState == .running, !InputOperations.gate.isBusy { engine.collapse() }
            case .dismissPress:
                opener.dismiss()
            }
        }
        followPanelPhase()
    }

    /// Keeps what depends on the panel's phase in step with it: whether the pointer's motion is followed at all,
    /// and a single tick when a closing delay runs out, instead of ticking while it runs.
    private func followPanelPhase() {
        pointerMonitor.panelPhase = interaction.phase
        tickTimer?.invalidate()
        tickTimer = nil
        guard case .leaving(let since) = interaction.phase else { return }
        let remaining = max(0, since + interaction.options.collapseDelay - ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(.tick) }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func renderPanel() {
        // After switching displays the panel waits for the first read, instead of showing a placeholder
        // that would be replaced at once.
        guard watcher.inventory.timestamp != .distantPast,
              let geometry = AccessibilityClient.menuBarGeometry(displayID: selectedDisplayID),
              let screen = screen(forDisplayID: geometry.display.id) else { return }
        let content = PanelContent(items: status.layout.hidden, emptyMessage: status.layout.contentState.message,
                                   failureMessage: status.lastPressFailure?.reason.panelSummary)
        let toggleWindow = geometry.windows.first { $0.id == watcher.inventory.controls?.toggle.id && $0.isDrawn }
        let toggleAnchor = toggleWindow.map { geometry.appKitFrame(from: $0.frame) }
        let anchor = toggleAnchor ?? clickedAnchor ?? geometry.fallbackPanelAnchor
        let screenGeometry = ScreenGeometry(frame: geometry.appKitFrame(from: geometry.display.frame), visibleFrame: screen.visibleFrame)
        panel.show(content, icons: icons, anchor: anchor, screen: screenGeometry)
    }

    private func screen(forDisplayID id: UInt32) -> NSScreen? {
        let screenNumberKey = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.first {
            ($0.deviceDescription[screenNumberKey] as? NSNumber)?.uint32Value == id
        }
    }

    private func press(_ key: ItemKey, button: ItemMouseButton) {
        Log.panel.info("press requested display=\(selectedDisplayID) item=\(key.bundleID)#\(key.slot) button=\(button.rawValue)")
        guard let item = watcher.inventory.items.first(where: { $0.id == key }) else {
            send(.pressFailed(.disappeared))
            return
        }
        let request = ItemOpener.Request(item: item, button: button, displayID: selectedDisplayID, engine: engine, panel: panel,
                                         controls: watcher.inventory.controls)
        opener.open(request) { [weak self] outcome in
            switch outcome {
            case .completed: self?.send(.menuClosed)
            case .dismissed: self?.send(.menuDismissed)
            case .switched(let key, let button): self?.send(.itemPressed(key, button))
            case .failed(let failure): self?.send(.pressFailed(failure))
            }
        }
    }

}
