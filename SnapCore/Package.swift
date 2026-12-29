// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnapCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "SnapCore", targets: ["SnapCore"])],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.21")],
    targets: [
        .target(name: "SnapCore", dependencies: ["ZIPFoundation"]),
        .testTarget(name: "SnapCoreTests", dependencies: ["SnapCore"]),
    ]
)
