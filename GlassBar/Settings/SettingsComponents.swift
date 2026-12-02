import AppKit
import SwiftUI

// MARK: - Glass

/// The sidebar's glass: the system's thinnest behind-window material with only a thin blue wash on it, so that the
/// colors and shapes behind the window come through, blurred. What is written on it brings its own backing.
struct SidebarGlass: View {
    var body: some View {
        ZStack {
            BehindWindowMaterial(material: .hudWindow)
            SettingsTheme.sidebarTint
        }
    }
}

/// The glass under the pages: the same material under a heavy veil (a light one, or a dark one in dark mode), so
/// that it reads as the more solid layer beside the sidebar. Faint washes of the app icon's violet and rose, away
/// from the sidebar, keep it from going flat gray over a plain background.
struct PageGlass: View {
    var body: some View {
        ZStack {
            BehindWindowMaterial(material: .hudWindow)
            SettingsTheme.pageVeil
            GeometryReader { geometry in
                let reach = geometry.size.width * 0.75
                ZStack {
                    wash(SettingsTheme.violetWash, center: .bottomTrailing, reach: reach)
                    wash(SettingsTheme.roseWash, center: .topTrailing, reach: reach)
                }
            }
        }
    }

    private func wash(_ color: Color, center: UnitPoint, reach: CGFloat) -> some View {
        RadialGradient(colors: [color, color.opacity(0)], center: center, startRadius: 0, endRadius: reach)
    }
}

/// A system material that shows what is behind the window, blurred.
private struct BehindWindowMaterial: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        // An inactive material is a solid color, and a menu bar app's window is often not the active one.
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The lit edge of a pane of glass lying on the window: a fine outline and a highlight along its top.
struct GlassRim<Outline: InsettableShape>: View {
    let outline: Outline

    var body: some View {
        ZStack {
            outline.strokeBorder(SettingsTheme.rimEdge, lineWidth: 0.5)
            outline.strokeBorder(
                LinearGradient(colors: [SettingsTheme.rimTop, SettingsTheme.rimTop.opacity(0)],
                               startPoint: .top, endPoint: .center),
                lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

extension Capsule {
    /// The capsule to use wherever it is outlined: a stroke along the default, continuous one grows a spike at each end.
    static let outlined = Capsule(style: .circular)
}

extension View {
    func glassSurface<Outline: InsettableShape>(_ outline: Outline, fill: Color = SettingsTheme.card) -> some View {
        background(fill, in: outline).overlay { GlassRim(outline: outline) }
    }
}

// MARK: - Page parts

struct PageHeader<Accessory: View>: View {
    private let title: String
    private let subtitle: String?
    private let accessory: Accessory

    init(title: String, subtitle: String? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(SettingsTheme.titleFont)
                    .tracking(0.5)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(SettingsTheme.smallFont)
                        .foregroundStyle(SettingsTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            accessory
        }
        .padding(.bottom, SettingsTheme.headerSpacing)
    }
}

extension PageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// The heading over a card, with a count where the card lists items.
struct SectionHeading: View {
    private static let lineHeight: CGFloat = 24
    private static let spacingBelow: CGFloat = 4
    /// All the room a heading takes above its card.
    static let height = lineHeight + spacingBelow

    let title: String
    var badge: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(SettingsTheme.headingFont)
            if let badge {
                Text(badge)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 5)
                    .frame(minWidth: 19, minHeight: 17)
                    .background(SettingsTheme.track, in: Capsule())
            }
        }
        .foregroundStyle(SettingsTheme.dim)
        .padding(.horizontal, 4)
        .frame(height: Self.lineHeight)
        .padding(.bottom, Self.spacingBelow)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A card of rows separated by hairlines, with an optional heading above it.
struct SettingsGroup<Content: View>: View {
    private let title: String?
    private let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: SettingsTheme.cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionHeading(title: title)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id {
                            SettingsTheme.hairline.frame(height: 0.5)
                        }
                        row
                    }
                }
            }
            .background(SettingsTheme.card)
            .clipShape(outline)
            .overlay { GlassRim(outline: outline) }
        }
        .padding(.bottom, SettingsTheme.groupSpacing)
    }
}

struct SettingsRow<Accessory: View>: View {
    private let title: String
    private let detail: String?
    private let glyph: SettingsGlyph?
    private let accessory: Accessory

    init(_ title: String, detail: String? = nil, glyph: SettingsGlyph? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.detail = detail
        self.glyph = glyph
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 11) {
                if let glyph {
                    SettingsGlyphTile(glyph: glyph)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail {
                        Text(detail)
                            .font(SettingsTheme.captionFont)
                            .foregroundStyle(SettingsTheme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            accessory
        }
        .padding(.horizontal, SettingsTheme.rowInset)
        .padding(.vertical, 6)
        .frame(minHeight: SettingsTheme.rowMinHeight)
    }
}

/// A row whose control needs the card's full width, below the title and the current value.
struct SettingsStackedRow<Control: View>: View {
    private let title: String
    private let valueText: String?
    private let control: Control

    init(_ title: String, valueText: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.valueText = valueText
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 0)
                if let valueText {
                    SettingsValueText(valueText)
                }
            }
            control
        }
        .padding(.horizontal, SettingsTheme.rowInset)
        .padding(.top, 8)
        .padding(.bottom, 9)
    }
}

/// The current value of a slider.
struct SettingsValueText: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(SettingsTheme.smallFont)
            .monospacedDigit()
            .foregroundStyle(SettingsTheme.dim)
            .lineLimit(1)
            .frame(minWidth: 58, alignment: .trailing)
    }
}

/// A note belonging to the group above it.
struct SettingsCaption: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(SettingsTheme.captionFont)
            .foregroundStyle(SettingsTheme.dim)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.top, -5)
    }
}

struct NoticeBanner: View {
    let text: String
    let isProgress: Bool

    var body: some View {
        HStack(spacing: 9) {
            if isProgress {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(SettingsTheme.warning)
                    .accessibilityHidden(true)
            }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(SettingsTheme.smallFont)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 36)
        .background(isProgress ? SettingsTheme.track : SettingsTheme.warningSoft,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.bottom, 12)
    }
}

// MARK: - Row glyphs

/// The small line drawings that lead the rows of the general page, on an 18-point grid.
enum SettingsGlyph {
    case accessibility, power, dock, reset, update

    fileprivate var path: Path {
        var path = Path()
        switch self {
        case .accessibility:
            path.addEllipse(in: CGRect(x: 7.4, y: 2, width: 3.2, height: 3.2))
            path.move(to: CGPoint(x: 3.2, y: 6.4))
            path.addCurve(to: CGPoint(x: 14.8, y: 6.4), control1: CGPoint(x: 7, y: 7.6), control2: CGPoint(x: 11, y: 7.6))
            path.addLines([CGPoint(x: 9, y: 7.4), CGPoint(x: 9, y: 10.8), CGPoint(x: 6.4, y: 15.8)])
            path.addLines([CGPoint(x: 9, y: 10.8), CGPoint(x: 11.6, y: 15.8)])
        case .power:
            path.addLines([CGPoint(x: 9, y: 2.5), CGPoint(x: 9, y: 8.5)])
            path.addArc(points: CGPoint(x: 9, y: 9.95), radius: 6.2, from: 234.5, to: -54.5)
        case .dock:
            path.addRoundedRect(in: CGRect(x: 2, y: 3, width: 14, height: 12), cornerSize: CGSize(width: 3, height: 3))
            path.addLines([CGPoint(x: 5, y: 11.8), CGPoint(x: 13, y: 11.8)])
        case .reset:
            path.addArc(points: CGPoint(x: 9, y: 9), radius: 5.95, from: 205.7, to: 530)
            path.addLines([CGPoint(x: 3.4, y: 2.8), CGPoint(x: 3.4, y: 6.6), CGPoint(x: 7.2, y: 6.6)])
        case .update:
            path.addLines([CGPoint(x: 9, y: 2.5), CGPoint(x: 9, y: 11)])
            path.addLines([CGPoint(x: 5.5, y: 7.8), CGPoint(x: 9, y: 11.3), CGPoint(x: 12.5, y: 7.8)])
            path.addLines([CGPoint(x: 3, y: 11.5), CGPoint(x: 3, y: 15), CGPoint(x: 15, y: 15), CGPoint(x: 15, y: 11.5)])
        }
        return path
    }
}

private extension Path {
    /// An arc as a run of short lines from one angle to another, in screen degrees (clockwise from the right).
    mutating func addArc(points center: CGPoint, radius: CGFloat, from start: CGFloat, to end: CGFloat) {
        let steps = 48
        addLines((0...steps).map { step in
            let radians = (start + (end - start) * CGFloat(step) / CGFloat(steps)) * .pi / 180
            return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
        })
    }
}

private struct SettingsGlyphTile: View {
    let glyph: SettingsGlyph

    var body: some View {
        glyph.path
            .stroke(SettingsTheme.accent, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            .frame(width: 18, height: 18)
            .frame(width: 28, height: 28)
            .glassSurface(RoundedRectangle(cornerRadius: 9, style: .continuous), fill: SettingsTheme.raised)
            .accessibilityHidden(true)
    }
}

// MARK: - Controls

struct StatusPill: View {
    enum Tone { case good, neutral, warning }

    let text: String
    let tone: Tone

    var body: some View {
        HStack(spacing: 5) {
            if tone == .good {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(text)
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(foreground)
        .padding(.horizontal, 10)
        .frame(height: 23)
        .background(background, in: Capsule())
    }

    private var foreground: Color {
        switch tone {
        case .good: return SettingsTheme.goodText
        case .neutral: return SettingsTheme.dim
        case .warning: return SettingsTheme.warning
        }
    }

    private var background: Color {
        switch tone {
        case .good: return SettingsTheme.goodSoft
        case .neutral: return SettingsTheme.track
        case .warning: return SettingsTheme.warningSoft
        }
    }
}

struct SettingsSwitch: View {
    private let title: String
    @Binding private var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Color.clear
        }
        .buttonStyle(SwitchTrackStyle(isOn: isOn))
        .accessibilityRepresentation {
            Toggle(title, isOn: $isOn)
        }
    }
}

/// A style of its own because only it learns that the switch is being pressed, which widens the knob.
private struct SwitchTrackStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(SettingsTheme.track)
            Capsule().fill(SettingsTheme.brand).opacity(isOn ? 1 : 0)
            Capsule()
                .fill(.white)
                .frame(width: configuration.isPressed ? 25 : 20, height: 20)
                .shadow(color: .black.opacity(0.28), radius: 2, y: 1.5)
                .padding(2)
        }
        .frame(width: 42, height: 24)
        .contentShape(Capsule())
        .animation(.spring(response: 0.34, dampingFraction: 0.64), value: isOn)
        .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

struct SettingsSlider<Value: BinaryFloatingPoint>: View where Value.Stride: BinaryFloatingPoint {
    private static var knobSize: CGSize { CGSize(width: 24, height: 18) }
    private static var trackHeight: CGFloat { 6 }

    let title: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    let step: Value
    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - Self.knobSize.width, 0)
            let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(SettingsTheme.track)
                    .frame(height: Self.trackHeight)
                Capsule()
                    .fill(SettingsTheme.brand)
                    .frame(width: fraction * travel + Self.knobSize.width / 2, height: Self.trackHeight)
                Capsule()
                    .fill(.white)
                    .frame(width: Self.knobSize.width, height: Self.knobSize.height)
                    .shadow(color: .black.opacity(0.3), radius: 2.5, y: 1.5)
                    .background {
                        Capsule()
                            .fill(SettingsTheme.accentSoft)
                            .padding(isDragging ? -6 : 0)
                    }
                    .scaleEffect(isDragging ? 1.18 : 1)
                    .offset(x: fraction * travel)
                    .animation(.spring(response: 0.25, dampingFraction: 0.65), value: isDragging)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isDragging) { _, state, _ in state = true }
                .onChanged { drag in
                    guard isEnabled, travel > 0 else { return }
                    value = value(atFraction: (drag.location.x - Self.knobSize.width / 2) / travel)
                })
        }
        .frame(height: 20)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: Value.Stride(step)) { Text(title) }
        }
    }

    private func value(atFraction fraction: CGFloat) -> Value {
        let clampedFraction = min(max(fraction, 0), 1)
        let unrounded = range.lowerBound + Value(clampedFraction) * (range.upperBound - range.lowerBound)
        let stepped = (unrounded / step).rounded() * step
        return min(max(stepped, range.lowerBound), range.upperBound)
    }
}

struct SettingsSegmentedControl<Option: Hashable>: View {
    let title: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                segment(option)
            }
        }
        .padding(2)
        .background(SettingsTheme.track, in: Capsule())
        .animation(.spring(response: 0.36, dampingFraction: 0.72), value: selection)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
        }
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = option == selection
        return Button {
            selection = option
        } label: {
            Text(label(option))
                .font(isSelected ? SettingsTheme.headingFont : SettingsTheme.smallFont)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(SettingsTheme.raised)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        SettingsButtonBody(configuration: configuration, isProminent: isProminent)
    }
}

/// A view of its own because a button style cannot hold the hover state.
private struct SettingsButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isProminent: Bool
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isProminent ? .white : SettingsTheme.text)
            .padding(.horizontal, 13)
            .frame(height: 27)
            .background {
                if isProminent {
                    Capsule.outlined
                        .fill(SettingsTheme.brand)
                        .shadow(color: SettingsTheme.brandGlow, radius: 6, y: 4)
                } else {
                    Capsule.outlined
                        .fill(SettingsTheme.raised)
                        .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                        .overlay { GlassRim(outline: Capsule.outlined) }
                }
            }
            .brightness(isHovered ? 0.04 : 0)
            .offset(y: isHovered ? -1 : 0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: isHovered)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: configuration.isPressed)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}
