import Foundation

public enum UserInputKind: Equatable, Sendable {
    /// A key or button going down.
    case press
    case pointerMotion
    /// Releases and scrolling.
    case other
}

/// How far a synthetic operation has got, which decides what the user's input does to it.
public enum InputStage: Equatable, Sendable {
    /// Nothing the user can see has happened yet: all input only postpones the operation.
    case waiting
    /// A click is about to be posted: a key or button press ends it, anything else postpones it.
    case borrowing
    /// The pointer has been taken for a drag: any input ends it, and motion leaves the pointer to the user.
    case owning
}

/// Which user input ends a synthetic pointer operation, and when the user last did anything.
public struct UserInputInterruption: Sendable {
    public private(set) var stage: InputStage
    /// The first input that ended the operation.
    public private(set) var abortingEvent: String?
    public private(set) var didUserMovePointer = false
    private var lastInputTime: TimeInterval

    public var isInterrupted: Bool { abortingEvent != nil }

    public init(startTime: TimeInterval, stage: InputStage) {
        lastInputTime = startTime
        self.stage = stage
    }

    public mutating func record(_ kind: UserInputKind, event: String, at time: TimeInterval) {
        lastInputTime = time
        if kind == .pointerMotion, stage == .owning {
            didUserMovePointer = true
        }
        let endsOperation: Bool
        switch stage {
        case .waiting: endsOperation = false
        case .borrowing: endsOperation = kind == .press
        case .owning: endsOperation = true
        }
        if endsOperation, abortingEvent == nil {
            abortingEvent = event
        }
    }

    public mutating func claimPointer() {
        stage = .owning
    }

    /// Ends one operation of a series. The next one waits again, and only input from now on counts against it;
    /// how long the user has been at rest carries over.
    public mutating func beginNextOperation() {
        stage = .waiting
        abortingEvent = nil
        didUserMovePointer = false
    }

    public func hasRested(for duration: TimeInterval, at time: TimeInterval) -> Bool {
        time - lastInputTime >= duration
    }
}

/// Why GlassBar could not take, or keep, the pointer for a synthetic operation.
public enum PointerTakeoverFailure: Error, Equatable, Sendable, CustomStringConvertible {
    case monitorUnavailable, userInput, pointerNeverRested, menuBarDidNotAppear, targetNotDrawn

    public var description: String {
        switch self {
        case .monitorUnavailable: return "无法监听用户输入，未发送事件。"
        case .userInput: return "检测到按键或鼠标操作，已中止。"
        case .pointerNeverRested: return "鼠标或按键一直在使用中，未开始操作。请停手后重试。"
        case .menuBarDidNotAppear: return "目标屏菜单栏没有显示出来，未发送事件。"
        case .targetNotDrawn: return "菜单栏已显示，但目标图标没有被绘制，请先腾出菜单栏空间。"
        }
    }
}
