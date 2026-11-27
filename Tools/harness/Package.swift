// swift-tools-version: 6.2
// Runs Mencal's Model, System and AppKit-only Menu unit tests without Xcode. link.sh sets up the harness in
// ${HARNESS_DIR:-<repo>/.build/harness}, with Sources and Tests as symlinks into a source folder (default: this repository);
// run `Tools/test-unit.sh` (or `swift test` there).
import PackageDescription
let settings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self), .enableUpcomingFeature("MemberImportVisibility"),
]
let package = Package(
    name: "MencalHarness",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "Mencal", path: "Sources/Mencal", swiftSettings: settings),
        .testTarget(name: "MencalTests", dependencies: ["Mencal"], path: "Tests/MencalTests", swiftSettings: settings),
    ]
)
