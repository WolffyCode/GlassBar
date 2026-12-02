import AppKit
import GlassBarCore
import GlassBarPanel
import SwiftUI

struct PanelPage: View {
    private static let delayStep: TimeInterval = 0.05
    private static let delaySliderWidth: CGFloat = 220

    @ObservedObject var store: SettingsStore
    @ObservedObject var status: StatusModel
    let icons: IconProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: SettingsPage.panel.title, subtitle: "收起的图标集中显示在菜单栏下方的一块玻璃面板里。")
            PanelPreviewStage(appearance: store.settings.appearance, hiddenItems: status.layout.hidden,
                              allItems: status.inventory.items, icons: icons)
                .padding(.bottom, SettingsTheme.groupSpacing)

            HStack(alignment: .top, spacing: SettingsTheme.columnSpacing) {
                SettingsGroup("图标") {
                    sizeRow("图标大小", \.appearance.iconSize, AppearanceSettings.iconSizeRange)
                    sizeRow("图标间距", \.appearance.iconGap, AppearanceSettings.iconGapRange)
                }
                SettingsGroup("外观") {
                    // The panel only has glass materials on macOS 26 and later.
                    if #available(macOS 26.0, *) {
                        SettingsStackedRow("玻璃材质") {
                            SettingsSegmentedControl(
                                title: "玻璃材质",
                                options: GlassMaterial.allCases,
                                label: Self.materialName,
                                selection: store.binding(\.appearance.material)
                            )
                        }
                    }
                    sizeRow("与菜单栏的距离", \.appearance.lift, AppearanceSettings.liftRange)
                }
            }

            SettingsGroup("交互") {
                SettingsRow("鼠标悬停时高亮") {
                    SettingsSwitch("鼠标悬停时高亮", isOn: store.binding(\.appearance.hoverHighlight))
                }
                SettingsRow("鼠标移开后自动收起") {
                    SettingsSwitch("鼠标移开后自动收起", isOn: store.binding(\.panel.autoCollapse))
                }
                SettingsRow("收起延迟") {
                    HStack(spacing: 10) {
                        SettingsSlider(title: "收起延迟", value: store.binding(\.panel.collapseDelay),
                                       range: PanelSettings.collapseDelayRange, step: Self.delayStep)
                            .frame(width: Self.delaySliderWidth)
                        SettingsValueText("\(Int((store.settings.panel.collapseDelay * 1000).rounded())) 毫秒")
                    }
                    .disabled(!store.settings.panel.autoCollapse)
                }
            }
            SettingsCaption("点击菜单栏里的 GlassBar 开关展开面板，再点一次或点击别处收起。点开图标菜单时面板保持展开。")
        }
    }

    private func sizeRow(_ title: String, _ keyPath: WritableKeyPath<AppSettings, CGFloat>, _ range: ClosedRange<CGFloat>) -> some View {
        SettingsStackedRow(title, valueText: "\(Int(store.settings[keyPath: keyPath])) pt") {
            SettingsSlider(title: title, value: store.binding(keyPath), range: range, step: 1)
        }
    }

    private static func materialName(_ material: GlassMaterial) -> String {
        switch material {
        case .clear: return "清透"
        case .standard: return "标准"
        case .rich: return "浓郁"
        }
    }
}

// MARK: - Panel preview

/// The top of a desktop with the panel hanging below the GlassBar toggle, placed like the real one.
private struct PanelPreviewStage: View {
    private static let menuBarHeight: CGFloat = 26
    private static let toggleWidth: CGFloat = 30
    /// The room of the system's items to the right of the toggle, up to the edge of the stage.
    private static let trailingItemsWidth: CGFloat = 112
    /// Tall enough for the largest icons at the largest distance from the menu bar.
    private static let height: CGFloat = 146
    private static let iconLimit = 5
    /// Shown while no menu bar item has been read; these apps come with every Mac.
    private static let sampleApps = [
        (bundleID: "com.apple.finder", name: "访达"),
        (bundleID: "com.apple.Safari", name: "Safari 浏览器"),
        (bundleID: "com.apple.mail", name: "邮件"),
        (bundleID: "com.apple.iCal", name: "日历"),
        (bundleID: "com.apple.Notes", name: "备忘录"),
    ]

    let appearance: AppearanceSettings
    let hiddenItems: [BarItem]
    let allItems: [BarItem]
    let icons: IconProvider

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: SettingsTheme.cardCornerRadius, style: .continuous)
        ZStack(alignment: .topTrailing) {
            PreviewWallpaper()
            menuBar
            PanelPreview(style: style, material: appearance.material, content: content, icons: icons)
                .fixedSize()
                .padding(.top, Self.menuBarHeight + appearance.lift)
                .padding(.trailing, Self.trailingItemsWidth)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .clipShape(outline)
        .overlay { GlassRim(outline: outline) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("面板外观实时预览")
    }

    private var menuBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("访达").fontWeight(.semibold)
                Text("文件")
                Text("编辑")
            }
            .padding(.leading, 14)
            Spacer(minLength: 0)
            // The same icon the menu bar toggle uses, pressed because the panel is open.
            Image(.menuBarIcon)
                .frame(width: Self.toggleWidth, height: Self.menuBarHeight - 4)
                .background(SettingsTheme.previewPressedItem, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            HStack(spacing: 12) {
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent")
                Text("9:41").monospacedDigit()
            }
            .fontWeight(.medium)
            .frame(width: Self.trailingItemsWidth)
        }
        .font(.system(size: 11.5))
        .frame(height: Self.menuBarHeight)
        .background(SettingsTheme.previewMenuBar)
    }

    private var style: PanelStyle {
        var style = PanelStyle()
        style.metrics = appearance.metrics
        style.highlightEnabled = appearance.hoverHighlight
        return style
    }

    private var content: PanelContent {
        let readItems = hiddenItems.isEmpty ? allItems : hiddenItems
        let samples = Self.sampleApps.map { app in
            BarItem(id: ItemKey(bundleID: app.bundleID, slot: 0), bundleID: app.bundleID, appName: app.name, title: "", frame: nil, positionState: .offScreen)
        }
        let shownItems = readItems.isEmpty ? samples : readItems
        return PanelContent(items: Array(shownItems.prefix(Self.iconLimit)), emptyMessage: nil, failureMessage: nil)
    }
}

/// The panel's own row of icons on the panel's own glass.
private struct PanelPreview: NSViewRepresentable {
    let style: PanelStyle
    let material: GlassMaterial
    let content: PanelContent
    let icons: IconProvider

    func makeNSView(context: Context) -> PanelGlassView {
        PanelGlassView(content: PanelRowView(style: style), cornerRadius: style.cornerRadius, fallbackBlending: .withinWindow)
    }

    func updateNSView(_ view: PanelGlassView, context: Context) {
        view.material = material
        guard let row = view.content as? PanelRowView else { return }
        row.style = style
        _ = row.show(content, icons: icons)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PanelGlassView, context: Context) -> CGSize? {
        style.size(forContentSize: style.iconRowSize(count: content.icons.count))
    }
}

/// A calm desktop in the app icon's colors, with enough shape behind the panel for its glass to show.
private struct PreviewWallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: SettingsTheme.previewSky, startPoint: .topLeading, endPoint: .bottomTrailing)
            PreviewHill(leadingHeight: 0.30, trailingHeight: 0.72)
                .fill(LinearGradient(colors: SettingsTheme.previewFarHill, startPoint: .leading, endPoint: .trailing))
            PreviewHill(leadingHeight: 0.12, trailingHeight: 0.46)
                .fill(LinearGradient(colors: SettingsTheme.previewNearHill, startPoint: .leading, endPoint: .trailing))
        }
    }
}

/// A long slope rising from the bottom edge; the heights are fractions of the stage.
private struct PreviewHill: Shape {
    let leadingHeight: CGFloat
    let trailingHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let start = CGPoint(x: rect.minX, y: rect.maxY - rect.height * leadingHeight)
        let end = CGPoint(x: rect.maxX, y: rect.maxY - rect.height * trailingHeight)
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end,
                      control1: CGPoint(x: rect.minX + rect.width * 0.35, y: start.y - rect.height * 0.28),
                      control2: CGPoint(x: rect.minX + rect.width * 0.62, y: end.y + rect.height * 0.42))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
