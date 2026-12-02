import AppKit
import GlassBarCore
import SwiftUI

/// A row picked up from the board, until it has taken a place again.
struct ItemDrag: Equatable {
    /// Tells one pickup from the next, so that the end of an earlier slide leaves a newer drag alone.
    let id = UUID()
    let key: ItemKey
    /// From the row's top left corner to the pointer; the row keeps hanging there while it is carried.
    let grip: CGSize
    /// In global coordinates, which stay true while the page scrolls under a pointer held still.
    var pointer: CGPoint
    /// Where on the board the row slides to once it is let go; nil while it is carried.
    var landing: CGPoint?

    var isCarried: Bool { landing == nil }

    /// The top left corner of the lifted row, in the coordinates of the board's rows.
    /// - Parameter rowsOrigin: Where those rows begin, in global coordinates.
    func rowOrigin(rowsOrigin: CGPoint) -> CGPoint {
        landing ?? CGPoint(x: pointer.x - grip.width - rowsOrigin.x, y: pointer.y - grip.height - rowsOrigin.y)
    }
}

private enum BoardMetrics {
    /// How far the pointer moves with the button down before a row comes up, so that a click stays a click.
    static let pickUpDistance: CGFloat = 4
    /// Rows making room and a released row sliding in share one spring, so that they arrive together.
    static let motion = Animation.spring(response: 0.34, dampingFraction: 0.82)
}

/// Where the two columns lie across a board of some width: shown items on the left, hidden ones on the right.
private struct ColumnFrames {
    /// The columns from left to right, each named by whether it holds the collapsed items.
    static let sides = [false, true]

    let boardWidth: CGFloat

    var columnWidth: CGFloat {
        max(0, (boardWidth - SettingsTheme.columnSpacing) / 2)
    }

    func originX(isCollapsed: Bool) -> CGFloat {
        isCollapsed ? columnWidth + SettingsTheme.columnSpacing : 0
    }
}

/// The two groups of menu bar items side by side, in menu bar order. A row can be picked up and put anywhere in
/// either group: it floats under the pointer while the other rows open a gap where it would land, and slides into
/// that gap when let go. Let go beside neither column, or ended with Esc, it goes back.
struct ItemBoard<Below: View>: View {
    @ObservedObject var status: StatusModel
    /// The listed apps, one per key.
    let items: [BarItem]
    let icons: IconProvider
    let actions: SettingsActions
    let search: ItemSearch
    /// What follows the board on the page, moving along as the board changes height.
    let below: Below
    @State private var drag: ItemDrag?
    @State private var rowHeights: [ItemKey: CGFloat] = [:]
    /// Where the rows of both columns lie, in global coordinates.
    @State private var rowsFrame = CGRect.zero
    /// True once Esc has ended a drag while the mouse button is still down.
    @State private var isGestureDismissed = false
    /// Falls back to false however the gesture ends, also when the system takes it away.
    @GestureState private var isGestureActive = false

    /// - Parameter initialDrag: A row that is already picked up when the board appears.
    init(status: StatusModel, items: [BarItem], icons: IconProvider, actions: SettingsActions, search: ItemSearch,
         initialDrag: ItemDrag? = nil, @ViewBuilder below: () -> Below) {
        self.status = status
        self.items = items
        self.icons = icons
        self.actions = actions
        self.search = search
        self.below = below()
        _drag = State(initialValue: initialDrag)
    }

    var body: some View {
        let arrangement = self.arrangement
        let isCarrying = drag?.isCarried == true
        VStack(alignment: .leading, spacing: 0) {
            headings(arrangement)
            columns(arrangement)
            below
        }
        .animation(BoardMetrics.motion, value: arrangement)
        .animation(BoardMetrics.motion, value: isCarrying)
        // Laid on after the animations, so that a carried row follows the pointer without lagging behind it.
        .overlay(alignment: .topLeading) { liftedRow }
        .onChange(of: isGestureActive) { _, isActive in
            guard !isActive else { return }
            isGestureDismissed = false
            // A gesture taken away ends without a release and its row has to go back. Asked for a turn later, so
            // that a release has had its say whichever of the two SwiftUI reports first.
            Task { putBack() }
        }
        .onChange(of: shownOrder) { _, shown in
            guard let drag, shown.slot(of: drag.key) == nil else { return }
            self.drag = nil
        }
        .carriedPointer(isCarrying ? drag?.pointer : nil)
        .modifier(EscapeKeyMonitor(isActive: isCarrying) {
            isGestureDismissed = true
            putBack()
        })
    }

    // MARK: Order

    /// Both whole groups, as they are or will be once the moves under way and waiting are made.
    private var order: ItemOrder {
        let listed = Set(items.map(\.id))
        return status.itemOrder.filter(listed.contains)
    }

    /// The rows in sight: those the search lets through.
    private var shownOrder: ItemOrder {
        let matching = Set(items.filter { search.matches($0.appName) }.map(\.id))
        return order.filter(matching.contains)
    }

    /// The rows as they lie now: while one is carried, a gap for it is open where it would land.
    private var arrangement: ItemOrder {
        let shown = shownOrder
        guard let drag, let placement = placement(ofDropping: drag, among: shown) else { return shown }
        return shown.applying(placement, to: drag.key)
    }

    /// What letting go of the row now would ask for; nil when that would leave it where it was.
    private func placement(ofDropping drag: ItemDrag, among shown: ItemOrder) -> MovePlacement? {
        guard drag.isCarried else { return nil }
        let others = shown.filter { $0 != drag.key }
        let dropColumns = DropColumns(width: rowsFrame.width, headingHeight: SectionHeading.height,
                                      visibleHeights: others.visible.map(height), hiddenHeights: others.hidden.map(height))
        let rowSize = CGSize(width: ColumnFrames(boardWidth: rowsFrame.width).columnWidth, height: height(of: drag.key))
        let rowFrame = CGRect(origin: drag.rowOrigin(rowsOrigin: rowsFrame.origin), size: rowSize)
        guard let slot = dropColumns.slot(for: rowFrame) else { return nil }
        return order.placement(dropping: drag.key, on: slot, among: shown)
    }

    private func height(of key: ItemKey) -> CGFloat {
        rowHeights[key] ?? ItemRow<EmptyView>.minHeight
    }

    private func rowOrigin(of key: ItemKey, in arrangement: ItemOrder) -> CGPoint? {
        guard let slot = arrangement.slot(of: key) else { return nil }
        let rowsAbove = arrangement.keys(collapsed: slot.collapsed).prefix(slot.index)
        return CGPoint(x: ColumnFrames(boardWidth: rowsFrame.width).originX(isCollapsed: slot.collapsed),
                       y: rowsAbove.map(height).reduce(0, +))
    }

    // MARK: Dragging

    private func carryGesture(of key: ItemKey) -> some Gesture {
        DragGesture(minimumDistance: BoardMetrics.pickUpDistance, coordinateSpace: .global)
            .updating($isGestureActive) { _, isActive, _ in isActive = true }
            .onChanged { carry(key, to: $0) }
            .onEnded { _ in release() }
    }

    private func carry(_ key: ItemKey, to value: DragGesture.Value) {
        guard !isGestureDismissed else { return }
        if drag?.key == key, drag?.isCarried == true {
            drag?.pointer = value.location
            return
        }
        guard let origin = rowOrigin(of: key, in: shownOrder) else { return }
        let grip = CGSize(width: value.startLocation.x - rowsFrame.minX - origin.x,
                          height: value.startLocation.y - rowsFrame.minY - origin.y)
        drag = ItemDrag(key: key, grip: grip, pointer: value.location)
    }

    private func release() {
        guard let released = drag, released.isCarried else { return }
        // The item may have stopped being movable while it was in the air.
        if canMove(status.itemState(of: released.key)), let placement = placement(ofDropping: released, among: shownOrder) {
            actions.move(released.key, placement)
        }
        land(released)
    }

    private func putBack() {
        guard let carried = drag, carried.isCarried else { return }
        land(carried)
    }

    /// Slides the row into the place it now has: the gap it was dropped into, or where it was picked up.
    private func land(_ released: ItemDrag) {
        // Read after any request, which has already given the row its new place.
        guard let landing = rowOrigin(of: released.key, in: shownOrder) else {
            drag = nil
            return
        }
        // Waited for to the last frame: the row takes over from the lifted one only once that has come to rest.
        withAnimation(BoardMetrics.motion, completionCriteria: .removed) {
            drag?.landing = landing
        } completion: {
            if drag?.id == released.id { drag = nil }
        }
    }

    // MARK: Views

    private func headings(_ arrangement: ItemOrder) -> some View {
        HStack(spacing: SettingsTheme.columnSpacing) {
            ForEach(ColumnFrames.sides, id: \.self) { isCollapsed in
                SectionHeading(title: groupTitle(isCollapsed: isCollapsed),
                               badge: badge(isCollapsed: isCollapsed, arrangement: arrangement))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func columns(_ arrangement: ItemOrder) -> some View {
        let shown = shownOrder
        return ItemColumnsLayout(minimumHeight: carryingHeight) {
            ForEach(ColumnFrames.sides, id: \.self) { isCollapsed in
                ColumnCard(emptyText: emptyText(isCollapsed: isCollapsed, arrangement: arrangement),
                           isReceiving: isReceiving(isCollapsed: isCollapsed, arrangement: arrangement))
                    .layoutValue(key: BoardPieceKey.self, value: .card(isCollapsed: isCollapsed))
            }
            // One list for both columns: a row that changes columns stays the same view, travels there, and keeps
            // the gesture that is carrying it.
            ForEach(items.filter { shown.slot(of: $0.id) != nil }) { item in
                if let slot = arrangement.slot(of: item.id) {
                    boardRow(item, at: slot)
                        .layoutValue(key: BoardPieceKey.self, value: .row(slot))
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rowsFrame = $0 }
        .padding(.bottom, SettingsTheme.groupSpacing)
    }

    /// While a row is carried the board keeps the height of its longest possible column, so that nothing below it
    /// moves back and forth as the gap changes columns.
    private var carryingHeight: CGFloat {
        guard let drag, drag.isCarried else { return 0 }
        let others = shownOrder.filter { $0 != drag.key }
        let visibleHeight = others.visible.map(height).reduce(0, +)
        let hiddenHeight = others.hidden.map(height).reduce(0, +)
        return max(visibleHeight, hiddenHeight) + height(of: drag.key)
    }

    /// The count of a column, as "in sight / all" while a search leaves some out. A carried row counts where the
    /// gap for it is.
    private func badge(isCollapsed: Bool, arrangement: ItemOrder) -> String {
        let shownCount = arrangement.keys(collapsed: isCollapsed).count
        let totalCount = shownCount + outOfSightCount(isCollapsed: isCollapsed)
        return shownCount == totalCount ? "\(totalCount)" : "\(shownCount)/\(totalCount)"
    }

    private func outOfSightCount(isCollapsed: Bool) -> Int {
        order.keys(collapsed: isCollapsed).count - shownOrder.keys(collapsed: isCollapsed).count
    }

    private func emptyText(isCollapsed: Bool, arrangement: ItemOrder) -> String? {
        guard arrangement.keys(collapsed: isCollapsed).isEmpty else { return nil }
        return outOfSightCount(isCollapsed: isCollapsed) > 0 ? "没有匹配的应用" : "这里还没有图标"
    }

    /// Whether the carried row would join this column from the other one.
    private func isReceiving(isCollapsed: Bool, arrangement: ItemOrder) -> Bool {
        guard let drag, drag.isCarried else { return false }
        let isGapHere = arrangement.slot(of: drag.key)?.collapsed == isCollapsed
        let cameFromHere = shownOrder.slot(of: drag.key)?.collapsed == isCollapsed
        return isGapHere && !cameFromHere
    }

    private func boardRow(_ item: BarItem, at slot: DropSlot) -> some View {
        let isLifted = drag?.key == item.id
        // A lifted row leaves its own place empty: that is the gap.
        return itemRow(item)
            .opacity(isLifted ? 0 : 1)
            .background {
                if isLifted {
                    LandingGap().opacity(drag?.isCarried == true ? 1 : 0)
                }
            }
            .overlay(alignment: .top) {
                if slot.index > 0 {
                    SettingsTheme.hairline.frame(height: 0.5)
                }
            }
            .contentShape(Rectangle())
            .gesture(carryGesture(of: item.id), isEnabled: canMove(status.itemState(of: item.id)))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeights[item.id] = $0 }
    }

    @ViewBuilder
    private var liftedRow: some View {
        if let drag, let item = items.first(where: { $0.id == drag.key }) {
            let origin = drag.rowOrigin(rowsOrigin: rowsFrame.origin)
            LiftedRow(isCarried: drag.isCarried) { itemRow(item) }
                .frame(width: ColumnFrames(boardWidth: rowsFrame.width).columnWidth)
                .offset(x: origin.x, y: SectionHeading.height + origin.y)
                .id(drag.id)
                .allowsHitTesting(false)
        }
    }

    private func itemRow(_ item: BarItem) -> some View {
        let itemState = status.itemState(of: item.id)
        let isInHiddenColumn = order.slot(of: item.id)?.collapsed == true
        return ItemRow(appName: item.appName, icon: icons.icon(for: item.bundleID), statusText: itemState.statusText,
                       isFailure: itemState.isFailure, match: search.matchedRange(in: item.appName)) {
            accessory(for: item, state: itemState, isInHiddenColumn: isInHiddenColumn)
        }
    }

    @ViewBuilder
    private func accessory(for item: BarItem, state itemState: ItemManagementState, isInHiddenColumn: Bool) -> some View {
        if let pendingMove = itemState.pendingMove {
            switch pendingMove.phase {
            case .moving:
                MovingIndicator()
            case .queued:
                if let withdrawal = itemState.withdrawalPlacement {
                    ItemRowButton(symbolName: "xmark", actionName: "取消排队", appName: item.appName) {
                        actions.move(item.id, withdrawal)
                    }
                }
            }
        } else if let retryPlacement = itemState.retryPlacement {
            RetryButton(appName: item.appName) {
                actions.move(item.id, retryPlacement)
            }
            .disabled(!canMove(itemState))
        } else {
            ItemRowButton(symbolName: isInHiddenColumn ? "eye" : "eye.slash",
                          actionName: isInHiddenColumn ? "设为常驻" : "收起到面板", appName: item.appName) {
                actions.setCollapsed(!isInHiddenColumn, item.id)
            }
            .disabled(!canMove(itemState))
        }
    }

    private func canMove(_ itemState: ItemManagementState) -> Bool {
        switch itemState.activity {
        case .idle, .failed: return status.runtimeState == .running
        case .moving, .unavailable: return false
        }
    }
}

// MARK: - Layout

private enum BoardPiece: Sendable {
    case card(isCollapsed: Bool)
    case row(DropSlot)
}

private struct BoardPieceKey: LayoutValueKey {
    static let defaultValue: BoardPiece? = nil
}

/// Lays the two columns side by side: each column's card behind its rows, the rows from the top in their order.
private struct ItemColumnsLayout: Layout {
    /// The least height to take, whatever the columns hold.
    let minimumHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let frames = ColumnFrames(boardWidth: proposal.replacingUnspecifiedDimensions().width)
        let columnHeights = ColumnFrames.sides.map { isCollapsed in
            height(of: rows(in: subviews, isCollapsed: isCollapsed), width: frames.columnWidth)
        }
        return CGSize(width: frames.boardWidth, height: max(columnHeights.max() ?? 0, minimumHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let frames = ColumnFrames(boardWidth: bounds.width)
        for subview in subviews {
            guard case .card(let isCollapsed) = subview[BoardPieceKey.self] else { continue }
            let columnRows = rows(in: subviews, isCollapsed: isCollapsed)
            let x = bounds.minX + frames.originX(isCollapsed: isCollapsed)
            let cardSize = ProposedViewSize(width: frames.columnWidth, height: height(of: columnRows, width: frames.columnWidth))
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: cardSize)
            var y = bounds.minY
            for row in columnRows {
                let rowProposal = ProposedViewSize(width: frames.columnWidth, height: nil)
                row.place(at: CGPoint(x: x, y: y), proposal: rowProposal)
                y += row.sizeThatFits(rowProposal).height
            }
        }
    }

    private func rows(in subviews: Subviews, isCollapsed: Bool) -> [LayoutSubview] {
        let placedRows = subviews.compactMap { subview -> (index: Int, subview: LayoutSubview)? in
            guard case .row(let slot) = subview[BoardPieceKey.self], slot.collapsed == isCollapsed else { return nil }
            return (slot.index, subview)
        }
        return placedRows.sorted { $0.index < $1.index }.map(\.subview)
    }

    /// An empty column keeps one row's room, to say so in.
    private func height(of columnRows: [LayoutSubview], width: CGFloat) -> CGFloat {
        guard !columnRows.isEmpty else { return ItemRow<EmptyView>.minHeight }
        let rowProposal = ProposedViewSize(width: width, height: nil)
        return columnRows.reduce(0) { $0 + $1.sizeThatFits(rowProposal).height }
    }
}

// MARK: - Pieces

private struct ColumnCard: View {
    let emptyText: String?
    /// Lit while a row from the other column would land in this one.
    let isReceiving: Bool

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: SettingsTheme.cardCornerRadius, style: .continuous)
        ZStack {
            if let emptyText {
                Text(emptyText)
                    .font(SettingsTheme.smallFont)
                    .foregroundStyle(SettingsTheme.dim)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassSurface(outline)
        .overlay {
            outline.strokeBorder(SettingsTheme.accent.opacity(isReceiving ? 0.7 : 0), lineWidth: 1.5)
        }
        .shadow(color: isReceiving ? SettingsTheme.brandGlow : .clear, radius: 13, y: 8)
        .animation(BoardMetrics.motion, value: isReceiving)
    }
}

/// The room held open for the carried row.
private struct LandingGap: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(SettingsTheme.accentSoft)
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
    }
}

/// The carried row, raised off its card: it rises as it is picked up and lies down again as it slides into place,
/// where it looks like any other row.
private struct LiftedRow<Content: View>: View {
    let isCarried: Bool
    @ViewBuilder let content: Content
    @State private var hasRisen = false

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let isRaised = hasRisen && isCarried
        content
            .background {
                outline.fill(SettingsTheme.floating)
                    .background(.regularMaterial, in: outline)
                    .overlay { GlassRim(outline: outline) }
                    .shadow(color: isRaised ? SettingsTheme.liftShadow : .clear, radius: 15, y: 11)
                    .opacity(isCarried ? 1 : 0)
            }
            .scaleEffect(isRaised ? 1.05 : 1)
            .rotationEffect(.degrees(isRaised ? -1.6 : 0))
            .onAppear {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) { hasRisen = true }
            }
    }
}

/// Calls back on Esc while active, wherever the keyboard focus is, and keeps that key press to itself.
private struct EscapeKeyMonitor: ViewModifier {
    private static let escapeKeyCode: UInt16 = 53

    let isActive: Bool
    let action: () -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: isActive) { _, isActive in
                if isActive {
                    startListening()
                } else {
                    stopListening()
                }
            }
            .onDisappear(perform: stopListening)
    }

    private func startListening() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == Self.escapeKeyCode else { return event }
            action()
            return nil
        }
    }

    private func stopListening() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }
}
