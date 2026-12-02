import AppKit

/// Lets Escape close a menu GlassBar shows under a panel icon. GlassBar stays in the background so that the app in
/// front keeps its focus, which leaves the menu without keyboard events: Escape would go to the app in front. While
/// the menu is open this tap takes Escape alone out of the keyboard stream and closes the menu with it; every
/// other key goes where it went before. Needs the Accessibility permission GlassBar already has.
///
/// The tap is served on a thread of its own rather than on the main thread, which runs the menu's tracking loop
/// meanwhile and need not serve the tap there: a tap whose callback does not run holds every key and is then
/// switched off by the system. The menu is closed on the main thread, in whatever mode the tracking loop runs.
/// The trace tells the three ways this can fail apart: no Escape seen, the close never run on the main thread, or
/// the close run with the menu staying open.
final class MenuEscapeTap: @unchecked Sendable {
    private static let escapeKeyCode: Int64 = 53
    /// Started on first use and kept: it sleeps in its run loop while no menu is open.
    private static let tapRunLoop: CFRunLoop = {
        var runLoop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            runLoop = CFRunLoopGetCurrent()
            RunLoop.current.add(Port(), forMode: .default)
            ready.signal()
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "com.wolffycode.glassbar.escape-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return runLoop!
    }()

    private let onEscape: @MainActor () -> Void
    private let openedAt = Date()
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var escapesSeen = 0
    private var closesRun = 0

    /// Nil when the system refuses the tap; the menu then closes only by a click, as before.
    @MainActor
    init?(onEscape: @escaping @MainActor () -> Void) {
        self.onEscape = onEscape
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<MenuEscapeTap>.fromOpaque(refcon).takeUnretainedValue()
            let isSwallowed = owner.handle(type, keyCode: event.getIntegerValueField(.keyboardEventKeycode))
            return isSwallowed ? nil : Unmanaged.passUnretained(event)
        }
        // Retained by the tap until `stop` lets go of both on the tap's own thread, after its last callback.
        let retained = Unmanaged.passRetained(self)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback, userInfo: retained.toOpaque()) else {
            retained.release()
            Log.panel.error("Escape tap refused; the menu closes by a click only")
            return nil
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopPerformBlock(Self.tapRunLoop, CFRunLoopMode.defaultMode.rawValue) {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }
        CFRunLoopWakeUp(Self.tapRunLoop)
        Log.panel.info("escape tap: on while the menu is open")
    }

    @MainActor
    func stop() {
        let elapsed = Int(Date().timeIntervalSince(openedAt) * 1000)
        let (seen, run) = lock.withLock { (escapesSeen, closesRun) }
        Log.panel.info("escape tap: off after \(elapsed)ms; Escape seen=\(seen), menu closes run on main=\(run)")
        CFRunLoopPerformBlock(Self.tapRunLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in
            let ended = lock.withLock { () -> CFMachPort? in
                defer { tap = nil }
                return tap
            }
            guard let ended else { return }
            CGEvent.tapEnable(tap: ended, enable: false)
            CFMachPortInvalidate(ended)
            Unmanaged.passUnretained(self).release()
        }
        CFRunLoopWakeUp(Self.tapRunLoop)
    }

    /// On the tap's thread. Whether the event is Escape, which the menu takes instead of the app in front.
    private func handle(_ type: CGEventType, keyCode: Int64) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Log.panel.error("escape tap switched off by the system (\(type.rawValue)); switching it on again")
            if let tap = lock.withLock({ tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard keyCode == Self.escapeKeyCode else { return false }
        guard type == .keyDown else { return true }
        let seen = lock.withLock { () -> Int in
            escapesSeen += 1
            return escapesSeen
        }
        Log.panel.info("escape tap: Escape \(seen) seen; closing the menu on the main thread")
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { [self] in
            let run = lock.withLock { () -> Int in
                closesRun += 1
                return closesRun
            }
            let mode = RunLoop.current.currentMode?.rawValue ?? "none"
            Log.panel.info("escape tap: close \(run) running on main in mode \(mode)")
            MainActor.assumeIsolated { onEscape() }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
        return true
    }
}
