// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SnapnameCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SnapnameCore", targets: ["SnapnameCore"]),
    ],
    targets: [
        .target(name: "SnapnameCore"),
        .testTarget(name: "SnapnameCoreTests", dependencies: ["SnapnameCore"]),
    ]
)
