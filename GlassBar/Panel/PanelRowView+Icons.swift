// The panel's views live in the GlassBarPanel module so that clicks on them can be tested.
import GlassBarCore
import GlassBarPanel

extension PanelRowView {
    /// Shows the content with each app's own icon.
    func show(_ content: PanelContent, icons: IconProvider) -> CGSize {
        show(content, image: { icons.icon(for: $0.bundleID) })
    }
}
