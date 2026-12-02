import AppKit
import ApplicationServices
import GlassBarCore

@MainActor
enum InputOperations {
    static var gate = InputOperationGate()
    static let eventTag: Int64 = 0x474C415353424152
    /// The raw event field that names the status item window GlassBar's own mouse events are meant for.
    static let itemWindowField = unsafeBitCast(UInt32(0x33), to: CGEventField.self)
    private static let statusWindowOwnerBundleID = "com.apple.controlcenter"

    /// Control Center owns every status item window, so a release meant for one goes to it too.
    static func statusWindowOwner() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: statusWindowOwnerBundleID).first?.processIdentifier
    }
}

@MainActor
final class UserInputWatch {
    static let modifierKeys: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    private(set) var interruption = UserInputInterruption(startTime: 0, stage: .owning)
    var interrupted: Bool { interruption.isInterrupted }
    private(set) var isActive = false
    private var global: Any?
    private var local: Any?

    func start(stage: InputStage = .owning) -> Bool {
        interruption = UserInputInterruption(startTime: ProcessInfo.processInfo.systemUptime, stage: stage)
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged]
        global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in self?.record(event) }
        local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.record(event)
            return event
        }
        isActive = global != nil && local != nil
        if !isActive { stop() }
        return isActive
    }

    func beginNextOperation() {
        interruption.beginNextOperation()
    }

    private func record(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != InputOperations.eventTag else { return }
        let kind = Self.kind(of: event)
        let location = event.cgEvent?.location
        // The system also reports movements that go nowhere, for instance when windows change under the pointer.
        if kind == .pointerMotion, event.deltaX == 0, event.deltaY == 0 { return }
        let description = "\(Self.name(of: event.type)) at \(location.map { "(\($0.x), \($0.y))" } ?? "unknown")"
        interruption.record(kind, event: description, at: ProcessInfo.processInfo.systemUptime)
    }

    private static func kind(of event: NSEvent) -> UserInputKind {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown:
            return .press
        case .flagsChanged:
            // Letting go of a modifier is the tail of an earlier press.
            return event.modifierFlags.isDisjoint(with: modifierKeys) ? .other : .press
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return .pointerMotion
        default:
            return .other
        }
    }

    private static func name(of type: NSEvent.EventType) -> String {
        switch type {
        case .leftMouseDown: return "leftMouseDown"
        case .leftMouseUp: return "leftMouseUp"
        case .rightMouseDown: return "rightMouseDown"
        case .rightMouseUp: return "rightMouseUp"
        case .otherMouseDown: return "otherMouseDown"
        case .otherMouseUp: return "otherMouseUp"
        case .mouseMoved: return "mouseMoved"
        case .leftMouseDragged: return "leftMouseDragged"
        case .rightMouseDragged: return "rightMouseDragged"
        case .otherMouseDragged: return "otherMouseDragged"
        case .scrollWheel: return "scrollWheel"
        case .keyDown: return "keyDown"
        case .keyUp: return "keyUp"
        case .flagsChanged: return "flagsChanged"
        default: return "event type \(type.rawValue)"
        }
    }

    func stop() {
        isActive = false
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil
        local = nil
    }
}
