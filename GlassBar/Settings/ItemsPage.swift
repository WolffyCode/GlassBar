import GlassBarCore
import SwiftUI

/// The two groups of menu bar items. A row shows where its item is, or where the moves under way are taking it.
struct ItemsPage: View {
    @ObservedObject var status: StatusModel
    let icons: IconProvider
    let actions: SettingsActions
    @Binding var searchText: String
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: SettingsPage.items.title, subtitle: "点按钮把图标移到另一组。") {
                ItemSearchField(text: $searchText, isFocused: $isSearchFocused)
            }
            if let notice {
                NoticeBanner(text: notice, isProgress: status.runtimeState == .loadingInventory)
            }
            ItemBoard(status: status, items: items, icons: icons, actions: actions, search: search) {
                unplacedSection
            }
        }
        // A button nobody sees or clicks, there to own the shortcut while this page is shown.
        .background {
            Button("搜索应用") { isSearchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Why the groups may be incomplete or cannot be changed right now.
    private var notice: String? {
        guard status.runtimeState == .running else { return status.runtimeState.message }
        guard case .unavailable(let reason) = status.layout.contentState else { return nil }
        return reason
    }

    private var search: ItemSearch {
        ItemSearch(searchText)
    }

    /// Two processes of one app share a key and therefore one state, so they get one row.
    private var items: [BarItem] {
        var seenKeys = Set<ItemKey>()
        return status.inventory.items.filter { seenKeys.insert($0.id).inserted }
    }

    /// Items whose group is unknown, listed under the reason so that a shared one is said only once.
    @ViewBuilder
    private var unplacedSection: some View {
        let unplaced = items.filter { status.itemOrder.slot(of: $0.id) == nil && search.matches($0.appName) }
        if !unplaced.isEmpty {
            SectionHeading(title: "无法确认位置", badge: "\(unplaced.count)")
            ForEach(groupedByReason(unplaced), id: \.reason) { group in
                SettingsGroup {
                    Text(group.reason)
                        .font(SettingsTheme.captionFont)
                        .foregroundStyle(group.isFailure ? SettingsTheme.warning : SettingsTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, SettingsTheme.rowInset)
                        .padding(.vertical, 9)
                    ForEach(group.items) { item in
                        ItemRow(appName: item.appName, icon: icons.icon(for: item.bundleID),
                                match: search.matchedRange(in: item.appName)) {
                            // Without a known position a waiting request cannot be withdrawn.
                            if status.itemState(of: item.id).pendingMove?.phase == .moving {
                                MovingIndicator()
                            }
                        }
                    }
                }
            }
        }
    }

    private func groupedByReason(_ unplaced: [BarItem]) -> [(reason: String, isFailure: Bool, items: [BarItem])] {
        var groups: [(reason: String, isFailure: Bool, items: [BarItem])] = []
        for item in unplaced {
            let itemState = status.itemState(of: item.id)
            let reason = itemState.statusText ?? StatusModel.unplacedReason
            if let index = groups.firstIndex(where: { $0.reason == reason }) {
                groups[index].items.append(item)
            } else {
                groups.append((reason, itemState.isFailure, [item]))
            }
        }
        return groups
    }
}

// MARK: - Search

private struct ItemSearchField: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        let isEditing = isFocused.wrappedValue
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(SettingsTheme.dim)
                .accessibilityHidden(true)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .focused(isFocused)
                .onExitCommand {
                    text = ""
                    isFocused.wrappedValue = false
                }
                .accessibilityLabel("搜索应用")
                // The field's own placeholder takes the text color and reads as something typed.
                .overlay(alignment: .leading) {
                    if text.isEmpty {
                        Text("搜索应用")
                            .foregroundStyle(SettingsTheme.faint)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .font(SettingsTheme.smallFont)
            Text("⌘F")
                .font(.system(size: 10.5))
                .foregroundStyle(SettingsTheme.faint)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .frame(width: isEditing ? 196 : 160, height: 30)
        .glassSurface(Capsule.outlined)
        .overlay {
            if isEditing {
                Capsule.outlined.strokeBorder(SettingsTheme.accent.opacity(0.6), lineWidth: 2)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isEditing)
    }
}

// MARK: - Moves under way

/// The bar under the icons page while items are being moved: which one, how many wait, and a way to withdraw
/// those. It has room of its own there, so it lies on no row, and coming from below it pushes none from under the
/// pointer.
struct MoveQueueBar: View {
    private static let size = CGSize(width: 420, height: 40)

    let progress: MoveProgress
    let appName: String
    let destination: String
    let cancelQueued: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SettingsSpinner()
            Text(progress.summary(appName: appName, destination: destination))
                .font(SettingsTheme.smallFont)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if progress.cancellableCount > 0 {
                Button("取消排队", action: cancelQueued)
                    .buttonStyle(SettingsButtonStyle())
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 7)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SettingsTheme.floating)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            SweepBar().frame(height: 2.5)
        }
        .clipShape(Capsule.outlined)
        .overlay { GlassRim(outline: Capsule.outlined) }
        .shadow(color: SettingsTheme.brandGlow, radius: 14, y: 9)
    }
}
