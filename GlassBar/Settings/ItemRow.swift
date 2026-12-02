import AppKit
import GlassBarCore
import SwiftUI

/// The name of the group an item is in or headed for.
func groupTitle(isCollapsed: Bool) -> String {
    isCollapsed ? "收起到面板" : "常驻菜单栏"
}

extension ItemManagementState {
    /// How the destination of a move of this item is named: the group it goes to, or a new place when it stays in
    /// its group.
    func destinationName(isCollapsed destination: Bool) -> String {
        destination == isCollapsed ? "新位置" : groupTitle(isCollapsed: destination)
    }

    /// What a row says under the app name. A move that has not finished is named with where it is headed.
    var statusText: String? {
        if let pendingMove {
            let phaseName = pendingMove.phase == .queued ? "排队中" : "移动中"
            return "\(phaseName) → \(destinationName(isCollapsed: pendingMove.collapsed))"
        }
        switch activity {
        case .idle: return nil
        case .moving: return "移动中…"
        case .failed(let failure): return failure.reason
        case .unavailable(let reason): return reason
        }
    }

    var isFailure: Bool {
        guard case .failed = activity else { return false }
        return true
    }
}

/// One app's menu bar item: its icon and name, what is happening to it, and the one thing to do about it.
struct ItemRow<Accessory: View>: View {
    static var minHeight: CGFloat { 44 }

    let appName: String
    let icon: NSImage?
    var statusText: String?
    var isFailure = false
    /// The part of the name a search matched.
    var match: Range<String.Index>?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 9) {
            ItemIcon(appName: appName, icon: icon)
            VStack(alignment: .leading, spacing: 1) {
                Text(markedName)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .help(appName)
                if let statusText {
                    Text(statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(isFailure ? SettingsTheme.warning : SettingsTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        // A line on its way out would fade across the name moving into its place.
                        .transition(.identity)
                        .contentTransition(.identity)
                }
            }
            Spacer(minLength: 0)
            accessory
        }
        .padding(.leading, 11)
        .padding(.trailing, 7)
        .padding(.vertical, 5)
        .frame(minHeight: Self.minHeight)
    }

    private var markedName: AttributedString {
        var name = AttributedString(appName)
        if let match, let marked = Range(match, in: name) {
            name[marked].backgroundColor = SettingsTheme.accentSoft
        }
        return name
    }
}

private struct ItemIcon: View {
    private static let side: CGFloat = 26

    let appName: String
    let icon: NSImage?

    var body: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: Self.side, height: Self.side)
                .accessibilityHidden(true)
        } else {
            // Like the panel, an app without an icon is named by its first characters.
            Text(String(appName.prefix(2)))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SettingsTheme.dim)
                .frame(width: Self.side, height: Self.side)
                .background(SettingsTheme.track, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

struct ItemRowButton: View {
    let symbolName: String
    let actionName: String
    let appName: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let isHighlighted = isHovered && isEnabled
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 13))
                .foregroundStyle(isHighlighted ? SettingsTheme.text : SettingsTheme.dim)
                .frame(width: 28, height: 28)
                .background(isHighlighted ? SettingsTheme.raised : .clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .scaleEffect(isHighlighted ? 1.1 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { isHovered = $0 }
        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: isHighlighted)
        .help(actionName)
        .accessibilityLabel("\(actionName)：\(appName)")
    }
}

struct RetryButton: View {
    let appName: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text("重试")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(SettingsTheme.warning)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(SettingsTheme.warningSoft, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel("重试移动：\(appName)")
    }
}

struct MovingIndicator: View {
    var body: some View {
        SettingsSpinner()
            .frame(width: 28, height: 28)
    }
}
