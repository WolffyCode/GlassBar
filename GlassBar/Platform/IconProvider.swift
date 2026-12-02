import AppKit

/// Resolves the owning application's declared icon; absence remains explicit rather than a generic app tile.
@MainActor
final class IconProvider {
    private var cache: [String: NSImage] = [:]

    func icon(for bundleID: String) -> NSImage? {
        if let cached = cache[bundleID] { return cached }
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }
        var url = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        while let candidate = url, candidate.path != "/", candidate.pathExtension != "app" {
            url = candidate.deletingLastPathComponent()
        }
        guard let url, url.pathExtension == "app", let bundle = Bundle(url: url) else {
            Log.panel.info("icon unavailable bundle=\(bundleID) reason=no owning application bundle")
            return nil
        }
        let info = bundle.infoDictionary ?? [:]
        let declaresIcon = info["CFBundleIconFile"] != nil || info["CFBundleIconName"] != nil || info["CFBundleIcons"] != nil || info["CFBundleIconFiles"] != nil
        guard declaresIcon else {
            Log.panel.info("icon unavailable bundle=\(bundleID) path=\(url.path) reason=no declared icon resource")
            return nil
        }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = image
        Log.panel.info("icon resolved bundle=\(bundleID) path=\(url.path)")
        return image
    }
}
