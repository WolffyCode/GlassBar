import SwiftUI

/// The narrow sidebar of pages. The selected page lies on a lit pill with a rail of light beside it, which glides
/// to whichever page is chosen next.
struct SettingsSidebar: View {
    private static let width: CGFloat = 96
    private static let itemSize = CGSize(width: 74, height: 70)
    private static let itemSpacing: CGFloat = 8
    /// Room for the window buttons above the first page.
    private static let topInset: CGFloat = 56

    @Binding var selection: SettingsPage
    @State private var hoveredPage: SettingsPage?

    var body: some View {
        ZStack(alignment: .top) {
            SelectionMarker(selection: selection)
                .frame(width: Self.itemSize.width, height: Self.itemSize.height)
                .offset(y: CGFloat(position(of: selection)) * (Self.itemSize.height + Self.itemSpacing))
                .animation(.spring(response: 0.42, dampingFraction: 0.68), value: selection)
            VStack(spacing: Self.itemSpacing) {
                ForEach(SettingsPage.allCases) { page in
                    SidebarItem(page: page, isSelected: selection == page, isHovered: hoveredPage == page,
                                iconScale: iconScale(of: page)) {
                        selection = page
                    }
                    .frame(width: Self.itemSize.width, height: Self.itemSize.height)
                    .onHover { isInside in
                        if isInside {
                            hoveredPage = page
                        } else if hoveredPage == page {
                            hoveredPage = nil
                        }
                    }
                }
            }
        }
        .padding(.top, Self.topInset)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { SidebarGlass() }
        .overlay(alignment: .trailing) {
            SettingsTheme.divider.frame(width: 1)
        }
    }

    private func position(of page: SettingsPage) -> Int {
        SettingsPage.allCases.firstIndex(of: page) ?? 0
    }

    /// The icon under the pointer swells, and its neighbors a little with it.
    private func iconScale(of page: SettingsPage) -> CGFloat {
        if hoveredPage == page { return 1.18 }
        if let hoveredPage, abs(position(of: hoveredPage) - position(of: page)) == 1 { return 1.07 }
        return selection == page ? 1.08 : 1
    }
}

/// The pill under the selected page, with a rim in the brand colors and the rail of light at the window's edge.
/// It stretches while it travels.
private struct SelectionMarker: View {
    private static let cornerRadius: CGFloat = 26

    let selection: SettingsPage
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        let isStill = isMotionReduced
        outline
            .fill(SettingsTheme.marker)
            .overlay { outline.strokeBorder(SettingsTheme.brand, lineWidth: 1.5).opacity(0.75) }
            .shadow(color: SettingsTheme.brandGlow, radius: 12, y: 9)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(SettingsTheme.brand)
                    .frame(width: 4, height: 26)
                    .shadow(color: SettingsTheme.brandGlow, radius: 4)
                    .offset(x: -7)
            }
            .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: selection) { marker, stretch in
                marker.scaleEffect(isStill ? CGSize(width: 1, height: 1) : stretch)
            } keyframes: { _ in
                KeyframeTrack(\.width) {
                    CubicKeyframe(0.9, duration: 0.18)
                    CubicKeyframe(1, duration: 0.28)
                }
                KeyframeTrack(\.height) {
                    CubicKeyframe(1.2, duration: 0.18)
                    CubicKeyframe(1, duration: 0.28)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct SidebarItem: View {
    let page: SettingsPage
    let isSelected: Bool
    let isHovered: Bool
    let iconScale: CGFloat
    let select: () -> Void

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Button(action: select) {
            VStack(spacing: 5) {
                SettingsPageIcon(page: page, isSelected: isSelected, isHovered: isHovered)
                    .scaleEffect(iconScale)
                    .offset(y: isHovered ? -1 : 0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: iconScale)
                Text(page.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .tracking(0.5)
                    .foregroundStyle(isSelected || isHovered ? SettingsTheme.text : SettingsTheme.dim)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // A backing under every unselected page keeps it readable while the sidebar itself stays clear.
                if !isSelected {
                    outline.fill(isHovered ? SettingsTheme.sidebarItemHover : SettingsTheme.sidebarItem)
                }
            }
            .contentShape(outline)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Page icons

/// The line icon of a page. It draws itself stroke by stroke, in the brand colors, when its page is selected.
private struct SettingsPageIcon: View {
    private static let side: CGFloat = 32
    private static let strokeDelay: Double = 0.07
    private static let selectedInk = LinearGradient(
        stops: [.init(color: Color(hex: 0x3F9BFF), location: 0),
                .init(color: Color(hex: 0x6F55F5), location: 0.55),
                .init(color: Color(hex: 0xD052CF), location: 1)],
        startPoint: UnitPoint(x: 2 / side, y: 4 / side), endPoint: UnitPoint(x: 30 / side, y: 28 / side))

    let page: SettingsPage
    let isSelected: Bool
    let isHovered: Bool
    /// Counts the selections, so that each one draws the icon anew.
    @State private var drawingCount = 0

    var body: some View {
        ZStack {
            ForEach(Array(page.iconStrokes.enumerated()), id: \.offset) { position, stroke in
                DrawnStroke(stroke: stroke, ink: ink, lineWidth: isSelected ? 2.35 : 2.1,
                            delay: Double(position) * Self.strokeDelay, drawingCount: drawingCount)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .onChange(of: isSelected) { _, isNowSelected in
            if isNowSelected { drawingCount += 1 }
        }
        .accessibilityHidden(true)
    }

    private var ink: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Self.selectedInk) }
        return AnyShapeStyle(isHovered ? SettingsTheme.text : SettingsTheme.dim)
    }
}

private struct DrawnStroke: View {
    let stroke: IconStroke
    let ink: AnyShapeStyle
    let lineWidth: CGFloat
    let delay: Double
    let drawingCount: Int
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    var body: some View {
        let stroke = stroke, ink = ink, lineWidth = lineWidth, isStill = isMotionReduced
        Color.clear
            .keyframeAnimator(initialValue: CGFloat(1), trigger: drawingCount) { _, drawn in
                StrokeShape(stroke: stroke, ink: ink, lineWidth: lineWidth, drawnFraction: isStill ? 1 : drawn)
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(0, duration: delay)
                CubicKeyframe(1, duration: 0.7)
            }
    }
}

/// A stroke drawn as far as the given fraction of its length; a dot fades in instead.
private struct StrokeShape: View {
    let stroke: IconStroke
    let ink: AnyShapeStyle
    let lineWidth: CGFloat
    let drawnFraction: CGFloat

    var body: some View {
        if stroke.isDot {
            stroke.path.fill(ink).opacity(Double(drawnFraction))
        } else {
            stroke.path
                .trim(from: 0, to: drawnFraction)
                .stroke(ink, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// One outline or filled dot of a page icon, on the icon's 32-point grid.
private struct IconStroke {
    let path: Path
    var isDot = false

    static func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, corner: CGFloat) -> IconStroke {
        IconStroke(path: Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: corner, style: .circular))
    }

    static func ring(_ x: CGFloat, _ y: CGFloat, radius: CGFloat) -> IconStroke {
        IconStroke(path: Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)))
    }

    static func dot(_ x: CGFloat, _ y: CGFloat, radius: CGFloat) -> IconStroke {
        IconStroke(path: ring(x, y, radius: radius).path, isDot: true)
    }

    static func line(from start: CGPoint, to end: CGPoint) -> IconStroke {
        var path = Path()
        path.addLines([start, end])
        return IconStroke(path: path)
    }
}

private extension SettingsPage {
    /// Capsules throughout, after the panel in the app icon: two switches, four tiles with one set apart, and the
    /// menu bar over the panel holding its icons.
    var iconStrokes: [IconStroke] {
        switch self {
        case .general:
            return [.box(4, 5.5, 24, 9, corner: 4.5), .dot(23, 10, radius: 2.4),
                    .box(4, 17.5, 24, 9, corner: 4.5), .dot(9, 22, radius: 2.4)]
        case .items:
            return [.box(5, 5, 9.5, 9.5, corner: 3.2), .box(17.5, 5, 9.5, 9.5, corner: 3.2),
                    .box(5, 17.5, 9.5, 9.5, corner: 3.2), .ring(22.25, 22.25, radius: 5)]
        case .panel:
            return [.line(from: CGPoint(x: 6, y: 6.5), to: CGPoint(x: 26, y: 6.5)), .box(3.5, 13, 25, 14, corner: 7),
                    .dot(10.5, 20, radius: 1.7), .dot(16, 20, radius: 1.7), .dot(21.5, 20, radius: 1.7)]
        }
    }
}
