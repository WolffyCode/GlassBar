public enum ItemCatalogPolicy {
    public static func includes(bundleID: String?, ownBundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return bundleID != ownBundleID && !bundleID.hasPrefix("com.apple.")
    }
}
