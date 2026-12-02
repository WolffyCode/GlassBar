import Foundation

/// The window GlassBar opens by itself when it starts.
public enum LaunchWindow: Equatable, Sendable {
    case none
    /// GlassBar lacks the Accessibility permission and cannot work without it, however it was started.
    case onboarding
    case settings

    /// How GlassBar was started.
    public enum Start: Equatable, Sendable {
        /// By the user, from the Dock, Finder, Launchpad or the command line.
        case byUser
        /// By macOS when the user logged in.
        case asLoginItem
        /// By the updater, once it has installed a new version.
        case afterUpdate
    }

    /// The updater marks a relaunch just before it quits GlassBar; a mark older than this was left by an update
    /// that never relaunched, and says nothing about the launch under way.
    public static let updateRelaunchWindow: TimeInterval = 120

    /// Started by the user, GlassBar shows its settings, since it has no other window; started by macOS at login or
    /// by the updater, it stays quiet unless it lacks the permission.
    public static func atLaunch(_ start: Start, needsPermission: Bool) -> LaunchWindow {
        if needsPermission { return .onboarding }
        return start == .byUser ? .settings : .none
    }

    /// Whether a relaunch mark left by the updater belongs to this launch.
    public static func isUpdateRelaunch(markedAt mark: Date?, now: Date) -> Bool {
        guard let mark else { return false }
        let age = now.timeIntervalSince(mark)
        return age >= 0 && age <= updateRelaunchWindow
    }
}
