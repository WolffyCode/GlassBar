import AppKit
import GlassBarCore
import SwiftUI

enum SettingsPage: CaseIterable, Identifiable {
    case general, items, panel

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return "通用"
        case .items: return "图标"
        case .panel: return "面板"
        }
    }
}

/// The settings window: a sidebar of pages on the left and the selected page on the right, each on its own glass.
struct SettingsRootView: View {
    static let windowTitle = "GlassBar 设置"
    static let windowSize = NSSize(width: 800, height: 620)
    /// Where pages scroll from: clear of the system's title bar. A scroll view touching it is stretched under it
    /// and given the system's edge effect, a band across the glass.
    private static let pageTop: CGFloat = 36
    /// Around the bar that follows the moves; enough for its glow to stay clear of the page above.
    private static let queueBarInset: CGFloat = 12

    @ObservedObject var store: SettingsStore
    @ObservedObject var status: StatusModel
    let updater: AppUpdater
    let icons: IconProvider
    let actions: SettingsActions
    @State private var selectedPage: SettingsPage
    /// What the icons page is searching for; it stays while the user looks at another page.
    @State private var searchText: String

    init(store: SettingsStore, status: StatusModel, updater: AppUpdater, icons: IconProvider, actions: SettingsActions,
         initialPage: SettingsPage = .general, initialSearchText: String = "") {
        self.store = store
        self.status = status
        self.updater = updater
        self.icons = icons
        self.actions = actions
        _selectedPage = State(initialValue: initialPage)
        _searchText = State(initialValue: initialSearchText)
    }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(selection: $selectedPage)
            VStack(spacing: 0) {
                scrollingPage
                moveQueueBar
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.72), value: status.moveProgress == nil)
            .padding(.top, Self.pageTop)
            .background { PageGlass() }
        }
        .font(SettingsTheme.bodyFont)
        .foregroundStyle(SettingsTheme.text)
        .ignoresSafeArea()
    }

    private var scrollingPage: some View {
        GeometryReader { viewport in
            ScrollView {
                page
                    .frame(maxWidth: SettingsTheme.pageWidthLimit, alignment: .leading)
                    .padding(.horizontal, SettingsTheme.pageInset)
                    .padding(.bottom, SettingsTheme.pageBottomInset)
                    // A page may push its last part to the bottom of the window.
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
            }
            // With a mouse connected the system would otherwise stand a solid scroll bar on the glass.
            .scrollIndicators(.never)
            .scrollsWithCarriedPointer()
            // A new identity per page starts every page at its top, and lets it rise into place.
            .id(selectedPage)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .identity))
        }
        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.38), value: selectedPage)
    }

    @ViewBuilder
    private var page: some View {
        switch selectedPage {
        case .general: GeneralPage(store: store, status: status, updater: updater)
        case .items: ItemsPage(status: status, icons: icons, actions: actions, searchText: $searchText)
        case .panel: PanelPage(store: store, status: status, icons: icons)
        }
    }

    @ViewBuilder
    private var moveQueueBar: some View {
        if selectedPage == .items, let progress = status.moveProgress {
            let key = progress.current.key
            let appName = status.inventory.items.first { $0.id == key }?.appName ?? key.bundleID
            let destination = status.itemState(of: key).destinationName(isCollapsed: progress.current.collapsed)
            MoveQueueBar(progress: progress, appName: appName, destination: destination,
                         cancelQueued: actions.cancelQueuedMoves)
                .padding(.vertical, Self.queueBarInset)
                // Gone at once when the moves end: the page takes its room back and a bar fading out would lie on it.
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .identity))
        }
    }
}

extension SettingsStore {
    /// A SwiftUI binding that writes through to the stored settings.
    func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        let store = self
        return Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { value in store.update { $0[keyPath: keyPath] = value } }
        )
    }
}
