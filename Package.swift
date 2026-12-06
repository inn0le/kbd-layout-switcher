// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KbdLayoutSwitcher",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure decision logic, no TIS/IOKit calls, so it can be unit-tested.
        .target(name: "SwitcherCore"),
        .executableTarget(
            name: "kbd-layout-switcher",
            dependencies: ["SwitcherCore"],
            // The watcher's state is touched from IOKit C callbacks and
            // main-queue closures; Swift 6 strict concurrency can't see that
            // they all run on the main run loop.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SwitcherCoreTests",
            dependencies: ["SwitcherCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
