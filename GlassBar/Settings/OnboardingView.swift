import SwiftUI

/// The first-launch window: asks for the permission GlassBar needs .
struct OnboardingView: View {
    @ObservedObject var status: StatusModel
    let onFinish: () -> Void

    private var needsPermission: Bool { !status.isTrusted }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("开始使用 GlassBar")
                .font(.title2.weight(.semibold))

            if needsPermission {
                VStack(alignment: .leading, spacing: 6) {
                    Label("需要辅助功能权限", systemImage: "hand.raised")
                        .font(.headline)
                    Text("GlassBar 通过辅助功能读取和触发菜单栏图标。请在「系统设置 › 隐私与安全性 › 辅助功能」里打开 GlassBar。")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("打开系统设置") {
                        AccessibilityClient.shared.requestTrust()
                        StatusModel.openAccessibilitySettings()
                    }
                }
            } else {
                Text("GlassBar 已经可以使用了。点击菜单栏里的 GlassBar 开关，就能打开面板。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("继续", action: onFinish)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear { status.refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status.refreshPermissions()
        }
    }
}
