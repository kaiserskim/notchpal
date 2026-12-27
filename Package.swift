// swift-tools-version:5.9
import PackageDescription

// NotchPalCore is plain Foundation so it builds and tests on any platform.
// The app itself needs the macOS SDK.
var targets: [Target] = [
    .target(name: "NotchPalCore"),
    .testTarget(name: "NotchPalCoreTests", dependencies: ["NotchPalCore"]),
]
var products: [Product] = [.library(name: "NotchPalCore", targets: ["NotchPalCore"])]

#if os(macOS)
targets.append(.executableTarget(name: "NotchPal", dependencies: ["NotchPalCore"]))
targets.append(.testTarget(name: "NotchPalTests", dependencies: ["NotchPal", "NotchPalCore"]))
products.append(.executable(name: "NotchPal", targets: ["NotchPal"]))
#endif

let package = Package(
    name: "NotchPal",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
