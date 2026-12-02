import CoreGraphics
import Foundation

public enum GlassMaterial: String, Codable, Sendable, Equatable, CaseIterable {
    case clear
    case standard
    case rich
}

public enum IconContent: String, Codable, Sendable, Equatable {
    case appIcon
    case snapshot
}

/// The sizes the panel is drawn with.
public struct PanelMetrics: Equatable, Sendable {
    public let iconSize: CGFloat
    public let iconGap: CGFloat
    /// Distance between the menu bar and the panel.
    public let lift: CGFloat

    public init(iconSize: CGFloat, iconGap: CGFloat, lift: CGFloat) {
        self.iconSize = iconSize
        self.iconGap = iconGap
        self.lift = lift
    }

    public static let `default` = PanelMetrics(iconSize: 26, iconGap: 8, lift: 10)
}

public struct GeneralSettings: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var showsInDock: Bool

    public init(isEnabled: Bool = true, showsInDock: Bool = false) {
        self.isEnabled = isEnabled
        self.showsInDock = showsInDock
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, showsInDock
    }

    // Every field is read on its own so that settings saved by an older or newer version still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        showsInDock = try container.decodeIfPresent(Bool.self, forKey: .showsInDock) ?? false
    }
}

public struct PanelSettings: Codable, Sendable, Equatable {
    public var autoCollapse: Bool
    public var collapseDelay: TimeInterval
    public static let collapseDelayRange: ClosedRange<TimeInterval> = 0 ... 5

    public init(autoCollapse: Bool = true, collapseDelay: TimeInterval = 0.35) {
        self.autoCollapse = autoCollapse
        self.collapseDelay = min(max(collapseDelay, Self.collapseDelayRange.lowerBound), Self.collapseDelayRange.upperBound)
    }
    public var timing: PanelTimingOptions {
        PanelTimingOptions(collapseDelay: collapseDelay, autoCollapse: autoCollapse)
    }
    private enum CodingKeys: String, CodingKey { case autoCollapse, collapseDelay }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(autoCollapse: try container.decodeIfPresent(Bool.self, forKey: .autoCollapse) ?? true,
                  collapseDelay: try container.decodeIfPresent(TimeInterval.self, forKey: .collapseDelay) ?? 0.35)
    }
}

public struct AppearanceSettings: Codable, Sendable, Equatable {
    public var material: GlassMaterial
    public var iconContent: IconContent
    public var iconSize: CGFloat
    public var iconGap: CGFloat
    public var lift: CGFloat
    public var hoverHighlight: Bool

    public static let iconSizeRange: ClosedRange<CGFloat> = 16 ... 48
    public static let iconGapRange: ClosedRange<CGFloat> = 0 ... 16
    public static let liftRange: ClosedRange<CGFloat> = 0 ... 40

    public init(
        material: GlassMaterial = .standard,
        iconContent: IconContent = .appIcon,
        iconSize: CGFloat = PanelMetrics.default.iconSize,
        iconGap: CGFloat = PanelMetrics.default.iconGap,
        lift: CGFloat = PanelMetrics.default.lift,
        hoverHighlight: Bool = true
    ) {
        self.material = material
        self.iconContent = iconContent
        self.iconSize = min(max(iconSize, Self.iconSizeRange.lowerBound), Self.iconSizeRange.upperBound)
        self.iconGap = min(max(iconGap, Self.iconGapRange.lowerBound), Self.iconGapRange.upperBound)
        self.lift = min(max(lift, Self.liftRange.lowerBound), Self.liftRange.upperBound)
        self.hoverHighlight = hoverHighlight
    }

    public var metrics: PanelMetrics {
        PanelMetrics(iconSize: iconSize, iconGap: iconGap, lift: lift)
    }

    private enum CodingKeys: String, CodingKey {
        case material, iconContent, iconSize, iconGap, lift, hoverHighlight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            material: try container.decodeIfPresent(GlassMaterial.self, forKey: .material) ?? .standard,
            iconContent: try container.decodeIfPresent(IconContent.self, forKey: .iconContent) ?? .appIcon,
            iconSize: try container.decodeIfPresent(CGFloat.self, forKey: .iconSize) ?? PanelMetrics.default.iconSize,
            iconGap: try container.decodeIfPresent(CGFloat.self, forKey: .iconGap) ?? PanelMetrics.default.iconGap,
            lift: try container.decodeIfPresent(CGFloat.self, forKey: .lift) ?? PanelMetrics.default.lift,
            hoverHighlight: try container.decodeIfPresent(Bool.self, forKey: .hoverHighlight) ?? true
        )
    }
}

/// Everything the user can configure.
public struct AppSettings: Codable, Sendable, Equatable {
    public var general: GeneralSettings
    public var panel: PanelSettings
    public var appearance: AppearanceSettings

    public init(general: GeneralSettings = GeneralSettings(), panel: PanelSettings = PanelSettings(), appearance: AppearanceSettings = AppearanceSettings()) {
        self.general = general
        self.panel = panel
        self.appearance = appearance
    }

    private enum CodingKeys: String, CodingKey {
        case general, panel, appearance
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        general = try container.decodeIfPresent(GeneralSettings.self, forKey: .general) ?? GeneralSettings()
        panel = try container.decodeIfPresent(PanelSettings.self, forKey: .panel) ?? PanelSettings()
        appearance = try container.decodeIfPresent(AppearanceSettings.self, forKey: .appearance) ?? AppearanceSettings()
    }
}

public enum SettingsError: Error, Equatable {
    /// The data was written by a newer version of GlassBar.
    case unsupportedVersion(Int)
}

/// Turns settings into bytes and back. The bytes carry a version number so older data can be migrated.
public enum SettingsCodec {
    public static let currentVersion = 2

    /// Version 1's default. Saved settings still carrying it follow the current default; any other gap is the user's own.
    private static let versionOneIconGap: CGFloat = 1

    private struct Envelope: Codable {
        let version: Int
        let settings: AppSettings
    }

    public static func encode(_ settings: AppSettings) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Envelope(version: currentVersion, settings: settings))
    }

    /// Throws `SettingsError.unsupportedVersion` for data from a newer version; callers then start from defaults.
    public static func decode(_ data: Data) throws -> AppSettings {
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard envelope.version <= currentVersion else {
            throw SettingsError.unsupportedVersion(envelope.version)
        }
        return migrate(envelope.settings, from: envelope.version)
    }

    /// Brings settings written by an older version up to date.
    static func migrate(_ settings: AppSettings, from version: Int) -> AppSettings {
        var settings = settings
        if version < 1 {
            settings = AppSettings()
        }
        if version < 2, settings.appearance.iconGap == versionOneIconGap {
            settings.appearance.iconGap = PanelMetrics.default.iconGap
        }
        return settings
    }
}
