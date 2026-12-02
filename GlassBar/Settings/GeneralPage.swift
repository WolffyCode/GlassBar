import AppKit
import GlassBarCore
import SwiftUI

struct GeneralPage: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var status: StatusModel
    @ObservedObject var updater: AppUpdater
    @State private var isConfirmingReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: SettingsPage.general.title)
            StatusHero(state: status.runtimeState, detail: "\(status.systemVersion) · \(status.engineName)",
                       isEnabled: store.binding(\.general.isEnabled))
                .padding(.bottom, SettingsTheme.headerSpacing)

            SettingsGroup("权限") {
                SettingsRow("辅助功能", detail: "用来移动和触发菜单栏图标", glyph: .accessibility) {
                    accessibilityControls
                }
            }

            SettingsGroup("启动") {
                SettingsRow("开机时自动启动", detail: status.loginItemError.map { "无法更改登录项：\($0)" }, glyph: .power) {
                    SettingsSwitch("开机时自动启动", isOn: Binding(
                        get: { status.loginItemEnabled },
                        set: { status.setLoginItem($0) }
                    ))
                }
                SettingsRow("在程序坞中显示图标", glyph: .dock) {
                    SettingsSwitch("在程序坞中显示图标", isOn: store.binding(\.general.showsInDock))
                }
            }

            SettingsGroup("更新") {
                SettingsRow("当前版本 \(status.appVersion)", detail: updater.isConfigured ? nil : "这个版本没有配置更新源", glyph: .update) {
                    HStack(spacing: 12) {
                        Button("检查更新") { updater.checkForUpdates() }
                            .buttonStyle(SettingsButtonStyle())
                            .disabled(!updater.canCheck)
                        SettingsSwitch("自动检查更新", isOn: Binding(
                            get: { updater.automaticallyChecks },
                            set: { updater.setAutomaticallyChecks($0) }
                        ))
                        .disabled(!updater.isConfigured)
                    }
                }
            }

            SettingsGroup {
                SettingsRow("恢复默认设置", glyph: .reset) {
                    Button("恢复…") { isConfirmingReset = true }
                        .buttonStyle(SettingsButtonStyle())
                }
            }

            Spacer(minLength: 0)
            AboutFooter(version: status.appVersion)
        }
        .confirmationDialog("恢复默认设置？", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("恢复默认设置", role: .destructive) { store.resetToDefaults() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("通用和面板设置会回到默认值。")
        }
        .refreshingPermissions(of: status)
    }

    private var accessibilityControls: some View {
        HStack(spacing: 12) {
            if status.isTrusted {
                StatusPill(text: "已授权", tone: .good)
                Button("在系统设置中打开…") { StatusModel.openAccessibilitySettings() }
                    .buttonStyle(SettingsButtonStyle())
            } else {
                StatusPill(text: "未授权", tone: .neutral)
                Button("授权…") {
                    AccessibilityClient.shared.requestTrust()
                    StatusModel.openAccessibilitySettings()
                }
                .buttonStyle(SettingsButtonStyle(isProminent: true))
            }
        }
    }
}

// MARK: - Status

/// Where GlassBar stands, drawn: the icons dropped into their capsule while it works, back up in the menu bar
/// while it does not. The master switch sits beside the picture it changes.
private struct StatusHero: View {
    let state: RuntimeState
    let detail: String
    @Binding var isEnabled: Bool

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: SettingsTheme.cardCornerRadius, style: .continuous)
        HStack(spacing: 18) {
            HeroScene(isCollecting: isCollecting)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    PulseDot(color: dotColor, isPulsing: state == .running || isWarning)
                    Text(stateName)
                        .font(.system(size: 19, weight: .bold))
                }
                Text(detail)
                    .font(SettingsTheme.captionFont)
                    .foregroundStyle(SettingsTheme.dim)
                    .padding(.leading, 4)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text("管理菜单栏图标")
                    .fontWeight(.semibold)
                SettingsSwitch("管理菜单栏图标", isOn: $isEnabled)
                Text("关闭后恢复系统原本的菜单栏")
                    .font(.system(size: 11))
                    .foregroundStyle(SettingsTheme.dim)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 112)
        .background {
            LinearGradient(stops: [.init(color: Color(hex: 0x4F94FF).opacity(0.2), location: 0),
                                   .init(color: Color(hex: 0x7A5CF6).opacity(0.1), location: 0.45),
                                   .init(color: .clear, location: 0.75)],
                           startPoint: .leading, endPoint: .trailing)
                .opacity(isCollecting ? 1 : 0.15)
                .clipShape(outline)
        }
        .glassSurface(outline)
    }

    private var isWarning: Bool {
        state == .permissionRequired || state == .unsupportedSystem
    }

    private var isCollecting: Bool {
        state == .running || state == .loadingInventory
    }

    private var stateName: String {
        switch state {
        case .running: return "运行正常"
        case .disabled: return "已停用"
        case .loadingInventory: return "读取中"
        case .permissionRequired: return "需要权限"
        case .unsupportedSystem: return "系统不支持"
        }
    }

    private var dotColor: NSColor {
        if isWarning { return SettingsTheme.warningDot }
        return state == .running ? SettingsTheme.runningDot : SettingsTheme.idleDot
    }
}

/// A small copy of the app icon that moves: three tiles either hang in the capsule or sit back in the menu bar.
private struct HeroScene: View {
    private static let size = CGSize(width: 150, height: 82)
    private static let tileColors: [(Color, Color)] = [
        (Color(hex: 0xFF9D8C), Color(hex: 0xFF3F6C)),
        (Color(hex: 0xFFD76A), Color(hex: 0xFF8C00)),
        (Color(hex: 0x7AF5BD), Color(hex: 0x0FAE6A)),
    ]

    let isCollecting: Bool
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: Color(hex: 0x4F94FF), location: 0),
                                   .init(color: Color(hex: 0x4A3FD0), location: 0.6),
                                   .init(color: Color(hex: 0x7A3FB4), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            menuBar
            capsule
            ForEach(Self.tileColors.indices, id: \.self) { index in
                tile(index)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(outline)
        .overlay { outline.strokeBorder(.white.opacity(0.35), lineWidth: 0.5) }
        .saturation(isCollecting ? 1 : 0.15)
        .shadow(color: SettingsTheme.brandGlow, radius: 9, y: 6)
        .accessibilityHidden(true)
    }

    private var menuBar: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.24)).frame(width: Self.size.width, height: 22)
            Rectangle().fill(.white.opacity(0.45)).frame(width: Self.size.width, height: 1).offset(y: 22)
            Circle().fill(.white.opacity(0.65)).frame(width: 8, height: 8).offset(x: 86, y: 7)
            Circle().fill(.white.opacity(0.65)).frame(width: 8, height: 8).offset(x: 100, y: 7)
            RoundedRectangle(cornerRadius: 4).fill(.white).frame(width: 12, height: 12).offset(x: 118, y: 5)
        }
    }

    private var capsule: some View {
        Capsule.outlined
            .fill(.white.opacity(0.3))
            .overlay { Capsule.outlined.strokeBorder(.white.opacity(0.75), lineWidth: 1) }
            .frame(width: 102, height: 32)
            .shadow(color: Color(hex: 0x0A0A46).opacity(0.35), radius: 7, y: 6)
            .scaleEffect(isCollecting ? 1 : 0.2, anchor: UnitPoint(x: 0.9, y: -0.6))
            .opacity(isCollecting ? 1 : 0)
            .offset(x: 24, y: 37)
            .animation(motion(delay: 0), value: isCollecting)
    }

    private func tile(_ index: Int) -> some View {
        let (light, deep) = Self.tileColors[index]
        let restingX = 36 + CGFloat(index) * 30
        let raisedX = restingX - 22 - CGFloat(index) * 6
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: [light, deep], startPoint: .top, endPoint: .bottom))
            .frame(width: 17, height: 17)
            .scaleEffect(isCollecting ? 1 : 0.65)
            .offset(x: isCollecting ? restingX : raisedX, y: isCollecting ? 45 : 5)
            .animation(motion(delay: Double(index) * 0.05), value: isCollecting)
    }

    private func motion(delay: Double) -> Animation? {
        isMotionReduced ? nil : .spring(response: 0.46, dampingFraction: 0.66).delay(delay)
    }
}

/// Which GlassBar this is, at the foot of the general page.
private struct AboutFooter: View {
    let version: String

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 40, height: 40)
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            Text("GlassBar \(version)")
                .fontWeight(.semibold)
            Text("所有数据都只在这台 Mac 上处理，不会上传。")
                .foregroundStyle(SettingsTheme.dim)
        }
        .font(SettingsTheme.captionFont)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

private extension View {
    /// Permissions change in System Settings, so they are read again whenever the user comes back.
    func refreshingPermissions(of status: StatusModel) -> some View {
        onAppear { status.refreshPermissions() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                status.refreshPermissions()
            }
    }
}
