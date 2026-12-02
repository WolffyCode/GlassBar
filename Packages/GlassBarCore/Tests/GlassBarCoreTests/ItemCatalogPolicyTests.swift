import XCTest
@testable import GlassBarCore

final class ItemCatalogPolicyTests: XCTestCase {
    func testOwnTwoSlotsCannotEnterTheCatalog() {
        for _ in 0...1 {
            XCTAssertFalse(ItemCatalogPolicy.includes(bundleID:"com.wolffycode.glassbar",ownBundleID:"com.wolffycode.glassbar"))
        }
    }
    func testThirdPartyAgentsAreNotDiscardedJustForLackingAnIcon() {
        XCTAssertTrue(ItemCatalogPolicy.includes(bundleID:"example.agent",ownBundleID:"com.wolffycode.glassbar"))
        XCTAssertFalse(ItemCatalogPolicy.includes(bundleID:"com.apple.controlcenter",ownBundleID:"com.wolffycode.glassbar"))
        XCTAssertFalse(ItemCatalogPolicy.includes(bundleID:nil,ownBundleID:"com.wolffycode.glassbar"))
    }
}
