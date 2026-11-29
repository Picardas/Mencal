// swift-tools-version: 6.2
// Runs all of Mencal's unit tests without the Xcode project or the app, building every source but the @main entry point
// (App/MencalMain.swift) as a library. link.sh sets up the harness in
// ${HARNESS_DIR:-<repo>/.build/harness}, with Sources and Tests as symlinks into a source folder (default: this repository);
// run `Tools/test-unit.sh` (or `swift test` there).
import PackageDescription
let settings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("MemberImportVisibility"),
    // What SWIFT_APPROACHABLE_CONCURRENCY = YES adds in Swift 6 mode (the other three it names are on in Swift 6).
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]
let package = Package(
    name: "MencalHarness",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "Mencal", path: "Sources/Mencal", swiftSettings: settings),
        .testTarget(name: "MencalTests", dependencies: ["Mencal"], path: "Tests/MencalTests", swiftSettings: settings),
    ]
)
