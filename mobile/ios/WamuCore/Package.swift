// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WamuCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "WamuCore", targets: ["WamuCore"])
    ],
    targets: [
        .target(name: "WamuCore"),
        .testTarget(name: "WamuCoreTests", dependencies: ["WamuCore"])
    ]
)
