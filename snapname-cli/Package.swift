// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "snapname-cli",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../SnapnameCore"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "snapname",
            dependencies: [
                .product(name: "SnapnameCore", package: "SnapnameCore"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
        .testTarget(
            name: "snapnameTests",
            dependencies: [
                "snapname",
                .product(name: "SnapnameCore", package: "SnapnameCore"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
    ]
)
