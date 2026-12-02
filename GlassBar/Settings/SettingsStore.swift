import Combine
import Foundation
import GlassBarCore

/// Loads, holds and saves the user's settings and layout rules.
@MainActor
final class SettingsStore: ObservableObject {
    private static let settingsKey = "settings"

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()

    /// Called after `settings` changed.
    var onChange: ((AppSettings) -> Void)?

    @Published private(set) var settings: AppSettings {
        didSet {
            save(settings, for: Self.settingsKey) { try SettingsCodec.encode($0) }
            onChange?(settings)
        }
    }

    /// Data that is corrupt or comes from a newer version falls back to the defaults.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let settings = defaults.data(forKey: Self.settingsKey).flatMap { try? SettingsCodec.decode($0) } ?? AppSettings()
        self.settings = settings
    }

    func update(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        settings = next
    }

    func resetToDefaults() {
        settings = AppSettings()
    }

    private func save<T>(_ value: T, for key: String, with encode: (T) throws -> Data) {
        guard let data = try? encode(value) else {
            Log.app.error("could not save \(key)")
            return
        }
        defaults.set(data, forKey: key)
    }
}
