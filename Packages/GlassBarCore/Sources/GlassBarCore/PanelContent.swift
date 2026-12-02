/// Everything the panel draws. Equal contents look the same, so an open panel is left alone for them,
/// however much the items' positions changed in between.
public struct PanelContent: Equatable, Sendable {
    public struct Icon: Equatable, Sendable {
        public let id: ItemKey
        public let bundleID: String
        public let appName: String
    }

    public let icons: [Icon]
    /// Why the last click failed, or why there is nothing to show.
    public let message: String?

    public init(items: [BarItem], emptyMessage: String?, failureMessage: String?) {
        icons = items.map { Icon(id: $0.id, bundleID: $0.bundleID, appName: $0.appName) }
        message = failureMessage ?? (items.isEmpty ? emptyMessage : nil)
    }
}
