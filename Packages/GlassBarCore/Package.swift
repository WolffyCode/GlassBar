// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GlassBarCore",
    platforms: [
        .macOS("15.0"),
    ],
    products: [
        .library(name: "GlassBarCore", targets: ["GlassBarCore"]),
        .library(name: "GlassBarPanel", targets: ["GlassBarPanel"]),
    ],
    targets: [
        .target(name: "GlassBarCore"),
        /// The panel's AppKit views, kept apart from the app so that clicks on real views can be tested.
        .target(name: "GlassBarPanel", dependencies: ["GlassBarCore"]),
        .testTarget(name: "GlassBarCoreTests", dependencies: ["GlassBarCore"]),
        .testTarget(name: "GlassBarPanelTests", dependencies: ["GlassBarPanel", "GlassBarCore"]),
    ]
)
