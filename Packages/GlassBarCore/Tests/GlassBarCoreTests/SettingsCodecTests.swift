import XCTest
@testable import GlassBarCore

final class SettingsCodecTests: XCTestCase {
    func testSettingsSurviveARoundTrip() throws {
        var settings = AppSettings()
        settings.panel.collapseDelay = 0.5
        settings.appearance.iconSize = 30
        settings.appearance.material = .rich

        let decoded = try SettingsCodec.decode(try SettingsCodec.encode(settings))

        XCTAssertEqual(decoded, settings)
    }

    func testMissingSectionsFallBackToTheirDefaults() throws {
        let json = #"{"version":1,"settings":{"panel":{"collapseDelay":0.9}}}"#

        let settings = try SettingsCodec.decode(Data(json.utf8))

        XCTAssertEqual(settings.panel.collapseDelay, 0.9)
        XCTAssertEqual(settings.appearance, AppSettings().appearance)
        XCTAssertEqual(settings.general, AppSettings().general)
    }

    func testAMissingFieldInsideASectionKeepsItsDefault() throws {
        let json = #"{"version":1,"settings":{"general":{"isEnabled":false}}}"#

        let settings = try SettingsCodec.decode(Data(json.utf8))

        XCTAssertFalse(settings.general.isEnabled)
        XCTAssertEqual(settings.general.showsInDock, AppSettings().general.showsInDock)
    }

    func testEmptySettingsUseEveryDefault() throws {
        let settings = try SettingsCodec.decode(Data(#"{"version":1,"settings":{}}"#.utf8))

        XCTAssertEqual(settings, AppSettings())
    }

    func testCorruptDataThrows() {
        XCTAssertThrowsError(try SettingsCodec.decode(Data("not json".utf8)))
    }

    func testAUnknownVersionThrowsSoTheCallerCanStartFromDefaults() {
        let json = #"{"version":99,"settings":{}}"#

        XCTAssertThrowsError(try SettingsCodec.decode(Data(json.utf8)))
    }

    func testDelaysAreKeptWithinSaneBounds() throws {
        let json = #"{"version":1,"settings":{"panel":{"collapseDelay":100},"appearance":{"iconSize":400,"iconGap":-2,"lift":999}}}"#

        let settings = try SettingsCodec.decode(Data(json.utf8))

        XCTAssertEqual(settings.panel.collapseDelay, 5)
        XCTAssertEqual(settings.appearance.iconSize, 48)
        XCTAssertEqual(settings.appearance.iconGap, 0)
        XCTAssertEqual(settings.appearance.lift, 40)
    }

    func testAnIconGapLeftAtTheVersionOneDefaultMovesToTheCurrentDefault() throws {
        let json = #"{"version":1,"settings":{"appearance":{"iconGap":1}}}"#

        let settings = try SettingsCodec.decode(Data(json.utf8))

        XCTAssertEqual(settings.appearance.iconGap, PanelMetrics.default.iconGap)
    }

    func testAnIconGapTheUserChoseSurvivesMigration() throws {
        let customInVersionOne = #"{"version":1,"settings":{"appearance":{"iconGap":3}}}"#
        let oldDefaultChosenLater = #"{"version":2,"settings":{"appearance":{"iconGap":1}}}"#

        XCTAssertEqual(try SettingsCodec.decode(Data(customInVersionOne.utf8)).appearance.iconGap, 3)
        XCTAssertEqual(try SettingsCodec.decode(Data(oldDefaultChosenLater.utf8)).appearance.iconGap, 1)
    }

    func testThePanelSettingsProvideTheTimingTheStateMachineNeeds() {
        var settings = AppSettings()
        settings.panel.collapseDelay = 0.9

        XCTAssertEqual(settings.panel.timing, PanelTimingOptions(collapseDelay: 0.9, autoCollapse: true))
    }

    func testTheAppearanceSettingsProvideThePanelSizes() {
        var settings = AppSettings()
        settings.appearance.iconSize = 30
        settings.appearance.iconGap = 3

        XCTAssertEqual(settings.appearance.metrics, PanelMetrics(iconSize: 30, iconGap: 3, lift: settings.appearance.lift))
    }

    func testTheAutoCollapseSwitchReachesTheStateMachine() {
        var settings = AppSettings()
        settings.panel.autoCollapse = false

        XCTAssertFalse(settings.panel.timing.autoCollapse)
        XCTAssertTrue(AppSettings().panel.timing.autoCollapse)
    }
}
