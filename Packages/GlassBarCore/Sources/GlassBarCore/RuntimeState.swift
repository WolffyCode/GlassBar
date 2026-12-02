public enum RuntimeState: String, Equatable, Sendable {
    case disabled, permissionRequired, loadingInventory, running, unsupportedSystem

    public var message: String {
        switch self {
        case .disabled: return "已停用，菜单栏已恢复"
        case .permissionRequired: return "需要辅助功能权限，菜单栏已恢复"
        case .loadingInventory: return "正在读取菜单栏图标"
        case .running: return "运行正常"
        case .unsupportedSystem: return "当前系统的隐藏引擎尚未实现，菜单栏已恢复"
        }
    }

    public static func evaluate(isEnabled: Bool, isTrusted: Bool, hasInventory: Bool, isEngineSupported: Bool = true) -> RuntimeState {
        guard isEnabled else { return .disabled }
        guard isEngineSupported else { return .unsupportedSystem }
        guard isTrusted else { return .permissionRequired }
        guard hasInventory else { return .loadingInventory }
        return .running
    }
}
